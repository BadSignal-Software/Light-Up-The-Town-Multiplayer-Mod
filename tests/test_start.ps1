# Run in Windows PowerShell. Keep the production Message and AdvanceLoad
# handlers, substituting in-memory transport, save and gameplay I/O.
$ErrorActionPreference = 'Stop'
$source = Get-Content -Raw (Join-Path $PSScriptRoot '../MultiplayerMod/RoomClient.cs')
$refs = 'System.dll','System.Core.dll','System.Windows.Forms.dll'
Add-Type -TypeDefinition $source -ReferencedAssemblies $refs
$source = $source.Replace('RoomClient','TestRoomClient')
$source = $source -replace '(?s)string HostCheckpoint\(\).*?void BeginPlay\(\)\s*\{.*?offset=0;', 'string HostCheckpoint(){return "saved";} void BeginPlay(){offset=0;'
$source = $source -replace '(?s)void Send\(string msg\).*?void Connect\(', 'string sent; void Send(string msg){sent=msg;} void Connect('
$source = $source.Replace('try {Backup();}', 'try { }')
$test = @'
    public static void RunTest(bool freshRoom, bool hostFirst) {
        var h=new TestRoomClient();
        var g=new TestRoomClient();
        h.fresh=freshRoom;h.role="host";g.role="join";
        h.Message("PAIR\tguest\t123");g.Message("PAIR\thost\t123");
        h.AdvanceLoad();g.AdvanceLoad();
        if(h.sent!="READY\t123" || g.sent!=h.sent)throw new Exception("transport blocked");
        h.Message("START\t123");g.Message("START\t123");
        h.AdvanceLoad();
        if(!freshRoom) {
            if(h.sent!="READY\t123")throw new Exception("stale checkpoint");
            h.opened=true;h.AdvanceLoad();
        }
        g.Message("DATA\told\tCAMP2\tcheckpoint\tnew");
        if(g.launched)throw new Exception("stale ticket");
        g.Message(h.sent);
        if(!g.launched || g.checkpoint!=(freshRoom?"new":"saved"))throw new Exception("guest did not launch");
        h.loaded=hostFirst;h.AdvanceLoad();
        g.loaded=true;g.AdvanceLoad();h.Message(g.sent);
        h.AdvanceLoad();
        if(!hostFirst && h.playing || g.playing)throw new Exception("early gameplay");
        h.loaded=true;h.AdvanceLoad();g.Message(h.sent);
        if(!h.playing || !g.playing)throw new Exception("stalled gameplay");
    }
'@
$source = $source.Replace('void Loop()', $test + ' void Loop()')
Add-Type -TypeDefinition $source -ReferencedAssemblies $refs -IgnoreWarnings
foreach ($fresh in $true,$false) {
    foreach ($first in $true,$false) { [TestRoomClient]::RunTest($fresh,$first) }
}
'All four loading checks passed'
