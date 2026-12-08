using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Windows.Media.Core;
using Windows.Media.Playback;
using HttpClient = Windows.Web.Http.HttpClient;

namespace Laydio;

public sealed partial class MainWindow : Window
{
    private readonly MediaPlayer _player = new() { AudioCategory = MediaPlayerAudioCategory.Media };
    private List<Track> _queue = [];
    private int _index;
    private int _request;

    public MainWindow()
    {
        InitializeComponent();
        ExtendsContentIntoTitleBar = true;
        Engine.Start();
        Player.SetMediaPlayer(_player);
        _player.MediaEnded += (_, _) => DispatcherQueue.TryEnqueue(async () => await Play(_index + 1));
        _player.MediaFailed += (_, _) => DispatcherQueue.TryEnqueue(() => NowPlaying.Text = "This song would not play.");
    }

    private async void OnSearch(AutoSuggestBox sender, AutoSuggestBoxQuerySubmittedEventArgs args)
    {
        var text = sender.Text.Trim();
        if (text.Length == 0) return;
        Busy.Visibility = Visibility.Visible;
        var found = await Engine.Search(text);
        if (text != sender.Text.Trim()) return;
        Results.ItemsSource = found;
        Busy.Visibility = Visibility.Collapsed;
    }

    private async void OnSourcesOpening(object? sender, object e)
    {
        var sources = await Engine.Sources();
        SourceList.Children.Clear();
        foreach (var source in sources)
        {
            var toggle = new ToggleSwitch { Header = source.Name, IsOn = source.Enabled };
            toggle.Toggled += (_, _) => Engine.SetSource(source.Id, toggle.IsOn);
            SourceList.Children.Add(toggle);
        }
    }

    private async void OnPlay(object sender, ItemClickEventArgs e)
    {
        _queue = (List<Track>)Results.ItemsSource;
        await Play(_queue.IndexOf((Track)e.ClickedItem));
    }

    private async Task Play(int index)
    {
        if (index < 0 || index >= _queue.Count) return;
        _index = index;
        var track = _queue[index];
        var mine = ++_request;
        _player.Source = null;
        NowPlaying.Text = $"{track.Title} · {track.Artist}";
        var (stream, error) = await Engine.Stream(track);
        if (mine != _request) return;
        if (stream is null) { NowPlaying.Text = error ?? "This song would not play."; return; }

        var uri = new Uri(stream.Url);
        MediaSource media;
        if (stream.Headers.Count == 0)
        {
            media = MediaSource.CreateFromUri(uri);
        }
        else
        {
            var client = new HttpClient();
            foreach (var header in stream.Headers) client.DefaultRequestHeaders.TryAppendWithoutValidation(header.Key, header.Value);
            var ranged = await HttpRandomAccessStream.Open(client, uri);
            if (mine != _request) return;
            media = MediaSource.CreateFromStream(ranged, ranged.ContentType);
        }
        _player.Source = media;
        _player.Play();
    }
}
