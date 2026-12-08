using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Dispatching;

namespace Laydio;

public sealed record Track(string Title, string Artist, string Source, string? Artwork, string Raw)
{
    public string Subtitle => $"{Artist} · {Source}";
}
public sealed record SourceItem(string Id, string Name, bool Enabled);
public sealed record StreamInfo(string Url, Dictionary<string, string> Headers);

/// <summary>The Swift engine (LaydioCore.dll). Its main-thread work runs only while pumped, so a timer pumps it while answers are due.</summary>
public static class Engine
{
    private const string Library = "LaydioCore";

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate void Callback(IntPtr context, int ok, IntPtr json);

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_start([MarshalAs(UnmanagedType.LPUTF8Str)] string directory, IntPtr certificates);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_pump();
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_sources(IntPtr context, Callback callback);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_set_source([MarshalAs(UnmanagedType.LPUTF8Str)] string id, int enabled);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_search([MarshalAs(UnmanagedType.LPUTF8Str)] string query, IntPtr context, Callback callback);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_stream([MarshalAs(UnmanagedType.LPUTF8Str)] string track, IntPtr context, Callback callback);

    private static DispatcherQueueTimer? _timer;
    // Keeps each delegate alive until the engine has answered.
    private static readonly HashSet<Callback> Waiting = [];

    public static void Start()
    {
        var directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Laydio");
        Directory.CreateDirectory(directory);
        laydio_start(directory, IntPtr.Zero);
        _timer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        _timer.Interval = TimeSpan.FromMilliseconds(16);
        _timer.Tick += (_, _) =>
        {
            laydio_pump();
            if (Waiting.Count == 0) _timer.Stop();
        };
    }

    private static Task<(bool Ok, string Json)> Ask(Action<Callback> call)
    {
        var done = new TaskCompletionSource<(bool, string)>();
        Callback? callback = null;
        callback = (_, ok, json) =>
        {
            Waiting.Remove(callback!);
            done.SetResult((ok != 0, Marshal.PtrToStringUTF8(json) ?? ""));
        };
        Waiting.Add(callback);
        call(callback);
        _timer!.Start();
        return done.Task;
    }

    public static async Task<List<SourceItem>> Sources()
    {
        var (ok, json) = await Ask(c => laydio_sources(IntPtr.Zero, c));
        if (!ok) return [];
        return JsonNode.Parse(json)!.AsArray().Select(s => new SourceItem((string)s!["id"]!, (string)s["name"]!, (bool)s["enabled"]!)).ToList();
    }

    public static void SetSource(string id, bool enabled)
    {
        laydio_set_source(id, enabled ? 1 : 0);
        _timer!.Start();
    }

    public static async Task<List<Track>> Search(string query)
    {
        var (ok, json) = await Ask(c => laydio_search(query, IntPtr.Zero, c));
        if (!ok) return [];
        return JsonNode.Parse(json)!["tracks"]!.AsArray().Select(t => new Track(
            (string)t!["title"]!,
            string.Join(", ", t["artists"]!.AsArray().Select(a => (string?)a!["name"])),
            (string)t["providerID"]!,
            (string?)t["thumbnails"]?.AsArray().LastOrDefault()?["url"],
            t.ToJsonString())).ToList();
    }

    public static async Task<(StreamInfo? Stream, string? Error)> Stream(Track track)
    {
        var (ok, json) = await Ask(c => laydio_stream(track.Raw, IntPtr.Zero, c));
        if (!ok) return (null, json);
        var node = JsonNode.Parse(json)!;
        var headers = node["headers"]?.AsObject().ToDictionary(h => h.Key, h => (string)h.Value!) ?? [];
        return (new StreamInfo((string)node["url"]!, headers), null);
    }
}
