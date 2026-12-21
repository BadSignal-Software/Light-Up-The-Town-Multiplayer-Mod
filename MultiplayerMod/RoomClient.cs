// Windows room helper. Loaded by Windows PowerShell in a background process.
// One writer for commands (Lua), one for status (this process). Never pass
// player text or network messages to the command shell.
using System;
using System.IO;
using System.Diagnostics;
using System.Net.WebSockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

public sealed class RoomClient
{
    const string Live="room.live", Command="room.command", Status="room.status";
    const string Inbox="luttnet_in.txt", Outbox="luttnet_out.txt";
    static readonly Encoding Utf8=new UTF8Encoding(false,true);
    readonly Stopwatch clock=Stopwatch.StartNew();
    readonly byte[] buffer=new byte[262144];
    readonly byte[] lines=new byte[65536];
    readonly StringBuilder pendingInbox=new StringBuilder();
    long inboxBlocked, outboxBlocked;
    string hello;
    bool cleanup;
    long cleanupAt;
    string operation="idle";
    string instance, role="-", name="-", code="-", peer="-", ticket="-", phase="idle";
    string notice="-", ping="-", peerPing="-", lastStatus="";
    long serial, offset, nextPing, lastReply, nextStatus, retryAt, nextLive;
    int used, retries;
    bool playing, loaded, launched, staging, resumeLive;
    bool fresh, opened, sentCheckpoint, mounted, peerMounted, transportReady;
    string checkpoint="-";
    long stageDeadline, nextCheckpoint, checkpointDeadline;
    Process game;

    // A crashed game stops updating room.live. Detect its process exit
    // separately so slow disk loads don't need a short heartbeat timeout.
    static Process RunningGame(string root)
    {
        string path=Path.GetFullPath(Path.Combine(root,@"..\..\..\LightUpTheTown-Win64-Shipping.exe"));
        foreach(Process p in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(path))) {
            try {
                if(String.Equals(p.MainModule.FileName,path,StringComparison.OrdinalIgnoreCase)) return p;
            } catch(System.ComponentModel.Win32Exception) { }
              catch(InvalidOperationException) { }
            p.Dispose();
        }
        return null;
    }

    static bool Busy(IOException error)
    {
        int code=error.HResult & 0xffff;
        return code==32 || code==33;
    }

    static bool ReplacePipe(string path,string marker)
    {
        FileStream file;
        try { file=new FileStream(path,FileMode.Create,FileAccess.Write,FileShare.Read); }
        catch(IOException ex) { if(Busy(ex)) return false; throw; }
        using(file) {
            byte[] bytes=Utf8.GetBytes(marker);
            file.Write(bytes,0,bytes.Length);
        }
        return true;
    }

    void CleanPipes()
    {
        cleanupAt=Now+250;
        try { cleanup=!(ReplacePipe(Inbox,"BYE\n") && ReplacePipe(Outbox,"")); }
        catch(IOException) { cleanup=true; }
        catch(UnauthorizedAccessException) { cleanup=true; }
    }

    string HostCheckpoint()
    {
        string dir=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                                "LightUpTheTown","Saved","SaveGames","LUTTSlots");
        string[] parts=Read(Path.Combine(dir,resumeLive?"room.export":"room.initial")).Split('\t');
        long stamp;
        if(parts.Length!=3 || parts[1]!=world || !long.TryParse(parts[0],out stamp) ||
           Math.Abs((DateTime.UtcNow-new DateTime(1970,1,1)).TotalSeconds-stamp)>(resumeLive?6:180) ||
           !Regex.IsMatch(parts[2],@"\A[a-zA-Z0-9_,. |\-]{1,16000}\z")) throw new IOException("No current checkpoint");
        return parts[2];
    }

    void BeginPlay()
    {
        cleanup=false;
        hello="HELLO\t"+role+"\t"+Guid.NewGuid().ToString("N")+"\n";
        inboxBlocked=Now;
        offset=0; playing=true; staging=false; retries=0;
    }

    bool StartPipes()
    {
        if(hello==null) return true;
        operation="start-pipes";
        // Keep receiving while the game releases its previous session files.
        if(!ReplacePipe(Outbox,"") || !ReplacePipe(Inbox,hello)) {
            if(Now-inboxBlocked>=10000) throw new IOException();
            return false;
        }
        hello=null;
        inboxBlocked=0;
        phase="playing";
        Notify("playing");
        return true;
    }
    string world="-", visibility="private";
    // Match the running Steam account to its locally cached profile name.
    // Never send account IDs or read the Steam account login name.
    static string Persona() {
        try {
            const string key=@"HKEY_CURRENT_USER\Software\Valve\Steam";
            string root=Microsoft.Win32.Registry.GetValue(key,"SteamPath",null) as string;
            uint account=unchecked((uint)(int)Microsoft.Win32.Registry.GetValue(key+@"\ActiveProcess","ActiveUser",0));
            if(account==0 || String.IsNullOrEmpty(root)) return "-";
            string id=(76561197960265728UL+account).ToString();
            string data=Read(Path.Combine(root,"config","loginusers.vdf"));
            var user=Regex.Match(data,"\""+id+"\"\\s*\\{([^}]*)\\}");
            var m=Regex.Match(user.Groups[1].Value,"\"PersonaName\"\\s*\"([^\"\\r\\n]+)\"",RegexOptions.IgnoreCase);
            string n=Regex.Replace(m.Groups[1].Value,@"[\p{Cc}\p{Cf}]","").Trim();
            if(n.Length>32) n=n.Substring(0,Char.IsHighSurrogate(n[31])?31:32);
            return n.Length==0?"-":n;
        } catch(Exception) {return "-";}
    }
    Uri endpoint;
    ClientWebSocket socket;
    Task<WebSocketReceiveResult> receiving;
    Task connecting;
    long Now { get {return clock.ElapsedMilliseconds;} }

    static string Read(string file)
    {
        try {return File.ReadAllText(file,Utf8).Trim();}
        catch(IOException) {return "";}
    }

    void Notify(string text) {notice=text; serial++;}

    void Publish()
    {
        string s=String.Join("\t",instance,phase,role,code,name,peer,ping,peerPing,
                             serial.ToString(),notice,ticket,visibility,launched?world:"-",checkpoint);
        if(s==lastStatus && Now<nextStatus) return;
        try {
            File.WriteAllText(Status+".tmp",s+"\n",Utf8);
            if(File.Exists(Status)) File.Replace(Status+".tmp",Status,null);
            else File.Move(Status+".tmp",Status);
            File.WriteAllText("room.beat",instance+"\t"+Now,Utf8);
            lastStatus=s; nextStatus=Now+2000;
        } catch(IOException) { } // Lua may have the old file open briefly.
    }

    void Backup()
    {
        string saved=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                                  "LightUpTheTown","Saved");
        string[] paths=Directory.GetFiles(Path.Combine(saved,"SaveGames"),"*.sav");
        if(paths.Length==0) {
            if(checkpoint=="new" || (role=="host" && fresh && !resumeLive)) return;
            throw new IOException("Missing saves");
        }
        string dir=Path.Combine(saved,"LUTTNet-backup-"+DateTime.Now.ToString("yyyyMMdd-HHmmss")
                                +"-"+Guid.NewGuid().ToString("N").Substring(0,8));
        Directory.CreateDirectory(dir);
        foreach(string p in paths) {
            var before=new FileInfo(p);
            long len=before.Length;
            DateTime when=before.LastWriteTimeUtc;
            File.Copy(p,Path.Combine(dir,before.Name));
            before.Refresh();
            if(len==0 || len!=before.Length || when!=before.LastWriteTimeUtc)
                throw new IOException("Save changed");
        }
    }

    void EndPlay()
    {
        pendingInbox.Clear();
        hello=null;
        inboxBlocked=outboxBlocked=0;
        if(playing) {
            playing=false;
            // The socket has stopped forwarding. Don't retain a session's
            // traffic or let an old HELLO and queued edits survive a rejoin.
            CleanPipes();
        }
        staging=false; checkpoint="-";
        transportReady=sentCheckpoint=mounted=peerMounted=false;
        peer="-"; ticket="-"; peerPing="-";
    }

    void Disconnect()
    {
        if(socket!=null) {socket.Abort(); socket.Dispose(); socket=null;}
        receiving=null; connecting=null; used=0; ping="-";
        EndPlay();
    }

    void Finish(string reason)
    {
        Disconnect();
        world="-";visibility="private";launched=false;loaded=opened=fresh=false;
        phase="idle"; role="-"; code="-"; retryAt=0;
        Notify(reason);
    }

    void Send(string msg)
    {
        operation="send";
        byte[] data=Utf8.GetBytes(msg);
        using(var timeout=new CancellationTokenSource(5000))
            socket.SendAsync(new ArraySegment<byte>(data),WebSocketMessageType.Text,true,
                             timeout.Token).GetAwaiter().GetResult();
    }

    void Connect()
    {
        operation="connect";
        string url=Read("room_url.txt");
        if(!Uri.TryCreate(url,UriKind.Absolute,out endpoint) ||
           (endpoint.Scheme!="wss" && !(endpoint.Scheme=="ws" && endpoint.IsLoopback))) {
            Finish("config");return;
        }
        socket=new ClientWebSocket();
        socket.Options.KeepAliveInterval=TimeSpan.FromSeconds(12);
        lastReply=Now;
        connecting=socket.ConnectAsync(endpoint,CancellationToken.None);
        phase="connecting";
    }

    void Lost(Exception error)
    {
        bool wasPlaying=playing || staging || launched || phase=="loading";
        // No player names, room credentials, paths or packet contents.
        string reason=!wasPlaying?"offline":
            (operation=="inbox" || operation=="outbox" || operation=="start-pipes")?"syncfile":"interrupted";
        try {
            File.WriteAllText("room_error.txt",DateTime.UtcNow.ToString("s")+" "+phase+" "+operation+
                " "+error.GetType().Name+" "+error.HResult.ToString("X8")+" lastRxMs="+(Now-lastReply),Utf8);
        } catch(IOException) { } catch(UnauthorizedAccessException) { }
        Disconnect();
        if(role=="-" || role=="list" || wasPlaying || ++retries>3) {Finish(reason);return;}
        phase="retry"; retryAt=Now+retries*2000;
        if(role=="host") code="-";
        Notify("retry");
    }

    void HandleCommand()
    {
        if(!File.Exists(Command)) return;
        string line=Read(Command);
        if(line=="") return;
        File.Delete(Command);
        string[] f=line.Split('\t');
        if(f.Length<2 || f[0]!=instance) return;
        string cmd=f[1];
        if(cmd=="EXIT" || cmd=="DISBAND") {
            if(socket!=null && socket.State==WebSocketState.Open)
                try {Send(cmd);} catch(Exception) { }
            Finish("closed"); return;
        }
        if(cmd=="COPY" && code!="-") {
            try {Clipboard.SetText(code);Notify("copied");}
            catch(Exception) {Notify("clipboard");}
            return;
        }
        if(role=="host" && (cmd=="public" || cmd=="private")) {
            Send("VIS\t"+cmd); return;
        }
        if(phase=="idle" && cmd=="list") {
            role="list";retries=0;Connect();return;
        }
        if(phase=="idle" && (cmd=="host" || cmd=="join") && f.Length==4) {
            name=Persona();
            if(name=="-") {Finish("steam");return;}
            if(cmd=="host") {
                if(f[2]!="public" && f[2]!="private") {Finish("invalid");return;}
                visibility=f[2];
                fresh=f[3]=="-";
                world=fresh?Guid.NewGuid().ToString("N"):f[3];
                if(!Regex.IsMatch(world,"^[a-f0-9]{32}$")) {Finish("invalid");return;}
            } else if(!Regex.IsMatch(f[3],@"^[0-9]{6}$")) {Finish("invalid");return;}
            code=cmd=="host"?"-":f[3];role=cmd;
            retries=0;
            Notify("connecting"); Connect();return;
        }
        if(cmd=="GO" && role=="host" && f.Length==3 && f[2]==ticket &&
           (phase=="room" || phase=="lobby")) {
            Send("GO\t"+ticket);return;
        }
        if(role=="host" && ticket!="-" && f.Length==3 && f[2]==ticket &&
           (cmd=="ACCEPT" || cmd=="DENY" || cmd=="KICK" || cmd=="BAN")) Send(cmd+"\t"+ticket);
    }

    void Message(string msg)
    {
        string[] f=msg.Split(new char[]{'\t'},3);
        if(f.Length<2) throw new IOException();
        switch(f[0]) {
        case "LIST":
            File.WriteAllText("room.list",instance+"\n"+msg.Substring(5),Utf8);
            Finish("listed");break;
        case "WORLDID":
            if(!Regex.IsMatch(f[1],"^[a-f0-9]{32}$") || (world!="-" && world!=f[1]))
                {Finish("invalid");break;}
            world=f[1];break;
        case "PROMOTE":
            if(staging && !loaded) {Finish("closed");break;}
            EndPlay();role="host";code=f[1];visibility=f[2];phase="solo";Notify("promoted");break;
        case "VIS": visibility=f[1];Notify("visibility");break;
        case "ROOM":
            if(visibility=="public") Send("VIS\tpublic");
            code=f[1]; phase="room"; Notify("created"); break;
        case "WAIT":
            phase="wait"; Notify("requested");break;
        case "ASK":
            peer=f[1]; ticket=f[2]; phase="ask"; Notify("request");break;
        case "SOLO":
            launched=true;phase="solo";Notify("paired");break;
        case "LOBBY":
            peer=f[1];ticket=f[2];phase="lobby";Notify("joined");break;
        case "PAIR":
            resumeLive=launched;
            transportReady=sentCheckpoint=mounted=peerMounted=false;
            stageDeadline=Now+180000;
            nextCheckpoint=checkpointDeadline=0;
            launched=role=="host";
            checkpoint="-";
            peer=f[1]; ticket=f[2]; phase="loading"; Notify("paired");break;
        case "START":
            if(f[1]!=ticket || !transportReady || staging) throw new IOException();
            staging=true;
            break;
        case "DATA":
            if(staging && f[1]==ticket) {
                const string prefix="CAMP2\tcheckpoint\t";
                if(role=="host" && sentCheckpoint && f[2]=="CAMP2\tmounted") peerMounted=true;
                else if(role=="join" && mounted && f[2]=="CAMP2\tbegin") BeginPlay();
                else if(role=="join" && !launched && f[2].StartsWith(prefix,StringComparison.Ordinal)
                        && Regex.IsMatch(f[2].Substring(prefix.Length),@"\A[a-zA-Z0-9_,. |\-]{1,16000}\z")) {
                    checkpoint=f[2].Substring(prefix.Length);
                    launched=true;phase="loading";Notify("paired");
                } else Finish("checkpoint");
                break;
            }
            if(playing && f[1]==ticket) {
                // Preserve local ownership of session markers even on a custom relay.
                foreach(string row in f[2].Split('\n')) {
                    if(row.Length>32768 || row.IndexOf('\r')>=0 || row.IndexOf('\0')>=0 ||
                       !Regex.IsMatch(row,@"^(WORLD|TOWN2|CAMP2|P|H|T|ACK|COAT|OWN|BEGIN2|ROW2|END2|EDIT2|REQUEST2)\t"))
                        throw new IOException();
                }
                operation="inbox";
                if(pendingInbox.Length+f[2].Length+1>2097152) throw new IOException();
                pendingInbox.Append(f[2]).Append('\n');
            }
            break;
        case "PONG":
            lastReply=Now;
            ping=Math.Max(0,Now-Int64.Parse(f[1])).ToString();
            break;
        case "PEERPING": peerPing=f[1];break;
        case "LEFT": EndPlay(); phase=launched?"solo":"room"; Notify(f[1]);break;
        case "END": Finish(f[1]=="offline" && playing?"interrupted":f[1]);break;
        default: throw new IOException();
        }
    }

    // Retry only opening a busy file. Never retry a partial write or socket
    // send. The next pump can still exchange heartbeats and movement.
    FileStream OpenPipe(bool inbound,ref long blocked)
    {
        operation=inbound?"inbox":"outbox";
        try {
            var file=inbound?new FileStream(Inbox,FileMode.Append,FileAccess.Write,FileShare.Read)
                            :new FileStream(Outbox,FileMode.Open,FileAccess.Read,FileShare.ReadWrite);
            blocked=0;
            return file;
        } catch(IOException e) {
            if(!Busy(e)) throw;
            if(blocked==0) blocked=Now;
            if(Now-blocked>=10000) throw;
            return null;
        }
    }

    void PumpIn()
    {
        if(pendingInbox.Length==0) return;
        using(var file=OpenPipe(true,ref inboxBlocked)) {
            if(file==null) return;
            byte[] bytes=Utf8.GetBytes(pendingInbox.ToString());
            file.Write(bytes,0,bytes.Length);
        }
        pendingInbox.Clear();
    }

    void PumpOut()
    {
        using(var file=OpenPipe(false,ref outboxBlocked)) {
            if(file==null) return;
            if(file.Length<offset) throw new IOException();
            if(file.Length==offset) return;
            file.Position=offset;
            int count=file.Read(lines,0,lines.Length), end=0, rows=0;
            for(int i=0;i<count;i++) {
                if(lines[i]!=10) continue;
                end=i+1;
                if(++rows==256) break;
            }
            if(end==0) {
                if(count==lines.Length) throw new IOException();
                return;
            }
            string body=Utf8.GetString(lines,0,end).Replace("\r\n","\n").TrimEnd('\n');
            if(body.Length>0) Send("DATA\t"+ticket+"\t"+body);
            offset+=end;
        }
    }

    void Pump()
    {
        if(phase=="retry" && Now>=retryAt) Connect();
        if(socket==null) return;
        if(connecting!=null) {
            operation="connect";
            if(!connecting.IsCompleted) {
                if(Now-lastReply>16000) throw new TimeoutException();
                return;
            }
            connecting.GetAwaiter().GetResult(); connecting=null;
            lastReply=Now;
            if(role=="list") Send("LIST\t3");
            else Send("OPEN\t3\t"+role+"\t"+name+"\t"+code+"\t"+(role=="host"?world:"-"));
            nextPing=0;
        }
        for(int i=0;i<16 && socket!=null;i++) {
            operation="receive";
            if(receiving==null)
                receiving=socket.ReceiveAsync(new ArraySegment<byte>(buffer,used,buffer.Length-used),CancellationToken.None);
            if(!receiving.IsCompleted) break;
            var r=receiving.GetAwaiter().GetResult(); receiving=null;
            if(r.MessageType!=WebSocketMessageType.Text) {
                operation="close-"+(int)r.CloseStatus.GetValueOrDefault();
                throw new IOException();
            }
            used+=r.Count;
            if(r.EndOfMessage) {
                operation="protocol";
                string text=Utf8.GetString(buffer,0,used);
                used=0;
                Message(text);
                lastReply=Now;
            }
            else if(used==buffer.Length) throw new IOException();
        }
        if(socket==null) return;
        // Drain already completed receives before judging a stalled tick.
        // Peer traffic proves the connection is alive even if PONG is delayed.
        if(Now-lastReply>16000) {operation="heartbeat";throw new TimeoutException();}
        if(role=="list") return;
        if(Now>=nextPing) {
            Send("PING\t"+Now+"\t"+(ping=="-"?"0":ping)); nextPing=Now+3000;
        }
        AdvanceLoad();
        if(playing && StartPipes()) {PumpIn();PumpOut();}
    }

    // READY opens the relay only. Never wait for the host's decoration
    // manager before telling the other PC to start a fresh game.
    void AdvanceLoad()
    {
        if(playing || ticket=="-" || (phase!="loading" && phase!="ready")) return;
        if(Now>=stageDeadline) {Finish("checkpoint");return;}
        if(!transportReady) {
            Send("READY\t"+ticket);
            transportReady=true;
        }
        if(!staging) return;
        if(role=="host" && !sentCheckpoint) {
            bool startFresh=fresh && !resumeLive;
            if(!startFresh && (!opened || Now<nextCheckpoint)) return;
            string progress;
            try {progress=startFresh?"new":HostCheckpoint();}
            catch(IOException) {
                // Save Manager publishes its export independently of room.live.
                // Never substitute a fresh game for a missing or stale save.
                if(checkpointDeadline==0) checkpointDeadline=Now+15000;
                nextCheckpoint=Now+250;
                if(Now>=checkpointDeadline) Finish("checkpoint");
                return;
            }
            Send("DATA\t"+ticket+"\tCAMP2\tcheckpoint\t"+progress);
            sentCheckpoint=true;
        }
        if(!launched || !loaded) return;
        if(!mounted) {
            try {Backup();} catch(Exception) {Finish("backup");return;}
            mounted=true;
            if(role=="join") Send("DATA\t"+ticket+"\tCAMP2\tmounted");
        }
        if(role=="host" && peerMounted) {
            Send("DATA\t"+ticket+"\tCAMP2\tbegin");
            BeginPlay();
        }
    }

    void Loop()
    {
        instance=Read(Live).Split('\t')[0];
        if(instance.Length==0) return;
        name=Persona();Notify("idle");
        try {
            while(true) {
                if(Now>=nextLive) {
                    nextLive=Now+500;
                    if(game!=null && game.HasExited) break;
                    int limit=phase=="loading" || (launched && !loaded) ? 180 : launched ? 60 : 15;
                    if((DateTime.UtcNow-File.GetLastWriteTimeUtc(Live)).TotalSeconds>limit) break;
                    string live=Read(Live);
                    if(live!="" && live.Split('\t')[0]!=instance) break;
                    loaded=world!="-" && live==instance+"\tplay\t"+world;
                    opened=loaded || (world!="-" && live==instance+"\topened\t"+world);
                }
                operation="command";
                try {HandleCommand();Pump();}
                catch(Exception e) {Lost(e);}
                if(cleanup && Now>=cleanupAt) CleanPipes();
                Publish();
                Thread.Sleep(socket==null?100:25);
            }
        } finally {Disconnect();}
    }

    public static void Run(string root)
    {
        Directory.SetCurrentDirectory(root);
        // Exclusive per-install lock also covers a double-click on the fallback launcher.
        FileStream guard;
        for(int i=0;;i++) {
            try {
                guard=new FileStream("room.lock",FileMode.OpenOrCreate,FileAccess.ReadWrite,FileShare.None);
                break;
            } catch(IOException) {
                if(i>=20) throw;
                Thread.Sleep(100);
            }
        }
        using(guard)
        using(Process game=RunningGame(root)) new RoomClient { game=game }.Loop();
    }
}
