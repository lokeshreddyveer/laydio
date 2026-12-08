# Runs the built engine for real: starts it, lists sources, writes to a fresh library, searches and resolves one stream.
# Usage: pwsh windows/smoke.ps1 <folder with LaydioCore.dll>
param([Parameter(Mandatory)][string]$Folder)
$ErrorActionPreference = "Stop"
$dll = (Resolve-Path (Join-Path $Folder "LaydioCore.dll")).Path
[void][System.Runtime.InteropServices.NativeLibrary]::Load($dll)
Add-Type -TypeDefinition @"
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
public static class Smoke {
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate void Callback(IntPtr context, int ok, IntPtr json);
    const string Dll = @"$dll";
    [DllImport(Dll)] static extern void laydio_start([MarshalAs(UnmanagedType.LPUTF8Str)] string dir, IntPtr certs);
    [DllImport(Dll)] static extern void laydio_pump();
    [DllImport(Dll)] static extern void laydio_sources(IntPtr context, Callback callback);
    [DllImport(Dll)] static extern void laydio_search([MarshalAs(UnmanagedType.LPUTF8Str)] string query, IntPtr context, Callback callback);
    [DllImport(Dll)] static extern void laydio_stream([MarshalAs(UnmanagedType.LPUTF8Str)] string track, IntPtr context, Callback callback);
    [DllImport(Dll)] static extern void laydio_call([MarshalAs(UnmanagedType.LPUTF8Str)] string method, [MarshalAs(UnmanagedType.LPUTF8Str)] string args, IntPtr context, Callback callback);
    [DllImport(Dll)] static extern void laydio_set_source([MarshalAs(UnmanagedType.LPUTF8Str)] string id, int enabled);
    public static void Set(string id, bool on) { laydio_set_source(id, on ? 1 : 0); for (var i = 0; i < 20; i++) { laydio_pump(); Thread.Sleep(10); } }
    static string Wait(string name, Action<Callback> call) {
        string answer = null;
        Callback callback = (c, ok, json) => answer = (ok != 0 ? "" : "ERROR ") + Marshal.PtrToStringUTF8(json);
        call(callback);
        var clock = Stopwatch.StartNew();
        while (answer == null) {
            laydio_pump();
            Thread.Sleep(10);
            if (clock.Elapsed.TotalSeconds > 40) { Console.WriteLine(name + ": NO ANSWER"); return "NO ANSWER"; }
        }
        GC.KeepAlive(callback);
        Console.WriteLine(name + " (" + clock.ElapsedMilliseconds + " ms): " + (answer.Length > 300 ? answer.Substring(0, 300) + "..." : answer));
        return answer;
    }
    public static void Start(string dir) { laydio_start(dir, IntPtr.Zero); }
    public static string Sources() { return Wait("sources", c => laydio_sources(IntPtr.Zero, c)); }
    public static string Search(string q) { return Wait("search", c => laydio_search(q, IntPtr.Zero, c)); }
    public static string Stream(string t) { return Wait("stream", c => laydio_stream(t, IntPtr.Zero, c)); }
    public static string Call(string m, string a) { return Wait(m, c => laydio_call(m, a, IntPtr.Zero, c)); }
}
"@
$data = Join-Path ([IO.Path]::GetTempPath()) ("laydio-diag-" + [guid]::NewGuid())
New-Item -ItemType Directory $data | Out-Null
[Smoke]::Start($data)
$ids = "audius","soundcloud","jiosaavn","youtube-music","itunes"
foreach ($id in $ids) { [Smoke]::Set($id, $false) }
Write-Host "no sources"; $null = [Smoke]::Search("daft punk")
foreach ($id in $ids) {
    Write-Host "== $id"
    [Smoke]::Set($id, $true); $null = [Smoke]::Search("daft punk"); [Smoke]::Set($id, $false)
}
Write-Host "== lyrics"
$null = [Smoke]::Call("lyrics", '{"track":{"id":"x","providerID":"jiosaavn","title":"Get Lucky","durationMs":248000,"artists":[{"name":"Daft Punk"}]}}')
