using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Dispatching;

namespace Laydio;

/// <summary>A song, album, artist or playlist. <c>Raw</c> is the engine's own JSON, handed back unchanged.</summary>
public sealed record Entry(string Kind, string Title, string Subtitle, string? Artwork, string Raw, string Key);
public sealed record Section(string Title, List<Entry> Items);
public sealed record Playlist(string Id, string Name, List<Entry> Tracks);
public sealed record LibraryData(List<Entry> Liked, List<Playlist> Playlists, List<Entry> Recent, List<Entry> Albums, List<Entry> Artists)
{
    public static LibraryData Empty => new([], [], [], [], []);
}
public sealed record Lyrics(List<(long At, string Text)> Timed, string? Plain);
public sealed record SourceItem(string Id, string Name, bool Enabled);
public sealed record StreamInfo(string Url, Dictionary<string, string> Headers);

/// <summary>The Swift engine (LaydioCore.dll). Its main-thread work runs only while pumped, so a timer pumps it while answers are due.</summary>
public static class Engine
{
    private const string Dll = "LaydioCore";

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate void Callback(IntPtr context, int ok, IntPtr json);

    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_start([MarshalAs(UnmanagedType.LPUTF8Str)] string directory, IntPtr certificates);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_pump();
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_sources(IntPtr context, Callback callback);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_set_source([MarshalAs(UnmanagedType.LPUTF8Str)] string id, int enabled);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_search([MarshalAs(UnmanagedType.LPUTF8Str)] string query, IntPtr context, Callback callback);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_stream([MarshalAs(UnmanagedType.LPUTF8Str)] string track, IntPtr context, Callback callback);

    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)]
    private static extern void laydio_call([MarshalAs(UnmanagedType.LPUTF8Str)] string method, [MarshalAs(UnmanagedType.LPUTF8Str)] string arguments, IntPtr context, Callback callback);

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
            var text = Marshal.PtrToStringUTF8(json) ?? "";
            // A failure arrives as {"error": words, "kind": case}; the words are what is shown.
            if (ok == 0) { try { text = JsonNode.Parse(text)?["error"]?.GetValue<string>() ?? text; } catch { } }
            done.SetResult((ok != 0, text));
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

    public static async Task<List<Entry>> Search(string query)
    {
        var (ok, json) = await Ask(c => laydio_search(query, IntPtr.Zero, c));
        return ok ? Entries(JsonNode.Parse(json)!["tracks"], "track") : [];
    }

    /// <summary>One argument for <see cref="Call"/>: an entry goes back under its kind's name.</summary>
    public static JsonObject Args(Entry entry) => new() { [entry.Kind] = JsonNode.Parse(entry.Raw) };

    private static async Task<JsonNode?> Call(string method, JsonObject? arguments = null)
    {
        var (ok, json) = await Ask(c => laydio_call(method, (arguments ?? []).ToJsonString(), IntPtr.Zero, c));
        return ok ? JsonNode.Parse(json) : null;
    }

    public static async Task<LibraryData?> LibraryCall(string method = "library", JsonObject? arguments = null)
    {
        if (await Call(method, arguments) is not { } o) return null;
        var playlists = o["playlists"]!.AsArray().Select(p => new Playlist((string)p!["id"]!, (string)p["name"]!, Entries(p["tracks"], "track"))).ToList();
        return new LibraryData(Entries(o["liked"], "track"), playlists, Entries(o["recent"], "track"), Entries(o["albums"], "album"), Entries(o["artists"], "artist"));
    }

    /// <summary>Home, search extras and artist pages. Null when the request failed.</summary>
    public static async Task<List<Section>?> Sections(string method, JsonObject? arguments = null)
    {
        var node = await Call(method, arguments);
        return node?.AsArray().Select(s => new Section((string)s!["title"]!,
            s["items"]!.AsArray().Select(i => { var kind = (string)i!["kind"]!; return ToEntry(kind, i[kind]!); }).ToList())).ToList();
    }

    public static async Task<List<Entry>?> Tracks(string method, JsonObject arguments) =>
        await Call(method, arguments) is { } node ? Entries(node, "track") : null;

    public static async Task<Lyrics?> Words(Entry track)
    {
        if (await Call("lyrics", Args(track)) is not JsonObject o) return null;
        var timed = o["synced"]?.AsArray().Select(l => ((long)l!["timeMs"]!, (string)l["text"]!)).ToList() ?? [];
        return new Lyrics(timed, (string?)o["plain"]);
    }

    private static List<Entry> Entries(JsonNode? list, string kind) => list?.AsArray().Select(t => ToEntry(kind, t!)).ToList() ?? [];

    private static Entry ToEntry(string kind, JsonNode o)
    {
        var artists = string.Join(", ", o["artists"]?.AsArray().Select(a => (string?)a!["name"]) ?? []);
        var subtitle = kind switch
        {
            "track" => artists,
            "album" => artists.Length > 0 ? artists : "Album",
            "playlist" => (string?)o["owner"] ?? "Playlist",
            _ => "Artist",
        };
        return new Entry(kind, (string?)o["title"] ?? (string?)o["name"] ?? "", subtitle,
            (string?)o["thumbnails"]?.AsArray().LastOrDefault()?["url"], o.ToJsonString(), $"{(string)o["providerID"]!}:{(string)o["id"]!}");
    }

    public static async Task<(StreamInfo? Stream, string? Error)> Stream(Entry track)
    {
        var (ok, json) = await Ask(c => laydio_stream(track.Raw, IntPtr.Zero, c));
        if (!ok) return (null, json);
        var node = JsonNode.Parse(json)!;
        var headers = node["headers"]?.AsObject().ToDictionary(h => h.Key, h => (string)h.Value!) ?? [];
        return (new StreamInfo((string)node["url"]!, headers), null);
    }
}
