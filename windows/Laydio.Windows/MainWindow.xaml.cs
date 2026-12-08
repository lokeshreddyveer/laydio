using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Media;
using Windows.Media.Core;
using Windows.Media.Playback;
using HttpClient = Windows.Web.Http.HttpClient;

namespace Laydio;

public sealed partial class MainWindow : Window
{
    private readonly MediaPlayer _player = new() { AudioCategory = MediaPlayerAudioCategory.Media };
    private List<Entry> _queue = [];
    private List<Entry> _inOrder = [];
    private int _index;
    private int _request;
    private Entry? _loaded;
    private LibraryData _library = LibraryData.Empty;
    private List<Section>? _home;
    private List<Entry> _results = [];
    private List<Section> _extras = [];
    // What is on screen: a menu tag, with opened albums, artists and playlists on top of it.
    private string _tab = "home";
    private readonly Stack<Entry> _pages = new();
    private int _view;
    private Lyrics? _words;
    private readonly List<TextBlock> _lines = [];
    private int _line = -1;

    public MainWindow()
    {
        InitializeComponent();
        ExtendsContentIntoTitleBar = true;
        Engine.Start();
        Player.SetMediaPlayer(_player);
        _player.CommandManager.NextBehavior.EnablingRule = MediaCommandEnablingRule.Always;
        _player.CommandManager.PreviousBehavior.EnablingRule = MediaCommandEnablingRule.Always;
        _player.CommandManager.NextReceived += (_, e) => { e.Handled = true; DispatcherQueue.TryEnqueue(async () => await Next()); };
        _player.CommandManager.PreviousReceived += (_, e) => { e.Handled = true; DispatcherQueue.TryEnqueue(async () => await Previous()); };
        _player.MediaEnded += (_, _) => DispatcherQueue.TryEnqueue(async () =>
        {
            if (RepeatButton.IsChecked == true) { _player.PlaybackSession.Position = TimeSpan.Zero; _player.Play(); }
            else await Next();
        });
        _player.MediaFailed += (_, _) => DispatcherQueue.TryEnqueue(() => NowArtist.Text = "This song would not play.");
        // Follows the lyrics; the timer does nothing unless they are on screen.
        var follow = DispatcherQueue.CreateTimer();
        follow.Interval = TimeSpan.FromMilliseconds(300);
        follow.Tick += (_, _) => FollowLyrics();
        follow.Start();
        Nav.SelectedItem = Nav.MenuItems[0];
        _ = Change("library");
    }

    // MARK: screens

    private void OnNavigate(NavigationView sender, NavigationViewSelectionChangedEventArgs args)
    {
        _tab = (string)((NavigationViewItem)args.SelectedItem).Tag;
        _pages.Clear();
        _ = Show();
    }

    private void OnBack(NavigationView sender, NavigationViewBackRequestedEventArgs args)
    {
        if (_pages.Count > 0) _pages.Pop();
        _ = Show();
    }

    private async Task Show()
    {
        var mine = ++_view;
        Nav.IsBackEnabled = _pages.Count > 0;
        Query.Visibility = _tab == "search" && _pages.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        Busy.Visibility = Visibility.Collapsed;
        Content.Items.Clear();
        _lines.Clear();
        if (_pages.TryPeek(out var page)) { await ShowPage(page, mine); return; }
        switch (_tab)
        {
            case "home":
                if (_home is null)
                {
                    Busy.Visibility = Visibility.Visible;
                    var loaded = await Engine.Sections("home");
                    if (mine != _view) return;
                    _home = loaded ?? [];
                    Busy.Visibility = Visibility.Collapsed;
                }
                if (_home.Count == 0) Note("Nothing to show yet. Search for a song, or check your connection and sources.");
                foreach (var section in _home) Add(section);
                break;
            case "search":
                foreach (var section in _extras) Add(section);
                if (_results.Count > 0) { Header("Songs"); Rows(_results); }
                break;
            case "library": ShowLibrary(); break;
            case "queue":
                for (var i = 0; i < _queue.Count; i++)
                {
                    var at = i;
                    var row = Row(_queue[i], () => _ = Play(at));
                    if (i == _index) row.Opacity = 0.6;
                    Content.Items.Add(row);
                }
                break;
            case "lyrics": await ShowLyrics(mine); break;
            case "sources":
                var sources = await Engine.Sources();
                if (mine != _view) return;
                foreach (var source in sources)
                {
                    var toggle = new ToggleSwitch { Header = source.Name, IsOn = source.Enabled };
                    toggle.Toggled += (_, _) => { Engine.SetSource(source.Id, toggle.IsOn); _home = null; };
                    Content.Items.Add(toggle);
                }
                break;
        }
    }

    private async Task ShowPage(Entry entry, int mine)
    {
        Header(entry.Title);
        Busy.Visibility = Visibility.Visible;
        var sections = entry.Kind == "artist"
            ? await Engine.Sections("artist", Engine.Args(entry))
            : await Engine.Tracks(entry.Kind, Engine.Args(entry)) is { } tracks ? [new Section("", tracks)] : null;
        if (mine != _view) return;
        Busy.Visibility = Visibility.Collapsed;
        if (sections is null) { Note("This page would not load."); return; }
        var songs = sections.SelectMany(s => s.Items).Where(e => e.Kind == "track").ToList();
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        buttons.Children.Add(Action("Play", () => _ = PlayList(songs, 0)));
        buttons.Children.Add(Action("Shuffle", () => _ = PlayList([.. songs.OrderBy(_ => Random.Shared.Next())], 0)));
        if (entry.Kind is "album" or "artist")
        {
            var kept = _library.Albums.Concat(_library.Artists).Any(e => e.Key == entry.Key);
            var label = entry.Kind == "album" ? (kept ? "Saved" : "Save") : (kept ? "Following" : "Follow");
            buttons.Children.Add(Action(label, async () =>
            {
                await Change(entry.Kind == "album" ? "saveAlbum" : "follow", Engine.Args(entry));
                await Show();
            }));
        }
        Content.Items.Add(buttons);
        foreach (var section in sections) Add(section);
    }

    private void ShowLibrary()
    {
        var name = new TextBox { PlaceholderText = "New playlist name", Width = 260 };
        var create = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        create.Children.Add(name);
        create.Children.Add(Action("Create", async () =>
        {
            if (name.Text.Trim().Length == 0) return;
            await Change("newPlaylist", new JsonObject { ["name"] = name.Text.Trim() });
            await Show();
        }));
        Content.Items.Add(create);
        foreach (var playlist in _library.Playlists)
        {
            Header($"{playlist.Name} · {playlist.Tracks.Count} songs");
            Content.Items.Add(Action("Delete playlist", async () =>
            {
                await Change("deletePlaylist", new JsonObject { ["id"] = playlist.Id });
                await Show();
            }));
            Rows(playlist.Tracks);
        }
        if (_library.Liked.Count > 0) { Header("Liked songs"); Rows(_library.Liked); }
        Add(new Section("Albums", _library.Albums));
        Add(new Section("Artists", _library.Artists));
        if (_library.Recent.Count > 0) { Header("Recently played"); Rows(_library.Recent); }
    }

    private async Task ShowLyrics(int mine)
    {
        _words = null;
        _line = -1;
        if (Current is not { } track) { Note("Play a song to see its lyrics."); return; }
        Busy.Visibility = Visibility.Visible;
        var words = await Engine.Words(track);
        if (mine != _view) return;
        Busy.Visibility = Visibility.Collapsed;
        if (words is null) { Note("No lyrics found."); return; }
        _words = words;
        var texts = words.Timed.Count > 0 ? words.Timed.Select(l => l.Text) : (words.Plain ?? "").Split('\n');
        foreach (var text in texts)
        {
            var line = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap, FontSize = 18, Opacity = words.Timed.Count > 0 ? 0.5 : 1 };
            _lines.Add(line);
            Content.Items.Add(line);
        }
    }

    private void FollowLyrics()
    {
        if (_words is not { Timed.Count: > 0 } words || _lines.Count == 0) return;
        var now = _player.PlaybackSession.Position.TotalMilliseconds;
        var line = words.Timed.FindLastIndex(l => l.At <= now);
        if (line == _line || line < 0 || line >= _lines.Count) return;
        if (_line >= 0 && _line < _lines.Count) _lines[_line].Opacity = 0.5;
        _line = line;
        _lines[line].Opacity = 1;
        Content.ScrollIntoView(_lines[line]);
    }

    // MARK: building blocks. Each clickable element carries its action in Tag.

    private void OnItem(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is FrameworkElement { Tag: Action action }) action();
    }

    private void Header(string text) => Content.Items.Add(new TextBlock { Text = text, FontSize = 20, Margin = new Thickness(0, 12, 0, 4) });

    private void Note(string text) => Content.Items.Add(new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap });

    private static Button Action(string label, Action action)
    {
        var button = new Button { Content = label };
        button.Click += (_, _) => action();
        return button;
    }

    private static Image Art(Entry entry, double size)
    {
        var image = new Image { Width = size, Height = size, Stretch = Microsoft.UI.Xaml.Media.Stretch.UniformToFill };
        if (Uri.TryCreate(entry.Artwork, UriKind.Absolute, out var uri)) image.Source = new BitmapImage(uri) { DecodePixelWidth = (int)size * 2 };
        return image;
    }

    private Grid Row(Entry entry, Action action)
    {
        var row = new Grid { ColumnSpacing = 12, Padding = new Thickness(0, 4, 0, 4), Tag = action, ContextFlyout = Menu(entry) };
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        row.ColumnDefinitions.Add(new ColumnDefinition());
        row.Children.Add(Art(entry, 44));
        var text = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        text.Children.Add(new TextBlock { Text = entry.Title, TextTrimming = TextTrimming.CharacterEllipsis });
        text.Children.Add(new TextBlock { Text = entry.Subtitle, Opacity = 0.7, FontSize = 12 });
        Grid.SetColumn(text, 1);
        row.Children.Add(text);
        return row;
    }

    private void Rows(List<Entry> list)
    {
        for (var i = 0; i < list.Count; i++)
        {
            var at = i;
            Content.Items.Add(Row(list[i], () => _ = PlayList(list, at)));
        }
    }

    private void Add(Section section)
    {
        if (section.Items.Count == 0) return;
        if (section.Title.Length > 0) Header(section.Title);
        if (section.Items.All(e => e.Kind == "track") && section.Title.Length == 0) { Rows(section.Items); return; }
        var shelf = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 12 };
        foreach (var entry in section.Items)
        {
            var card = new StackPanel { Width = 140 };
            card.Children.Add(Art(entry, 140));
            card.Children.Add(new TextBlock { Text = entry.Title, TextTrimming = TextTrimming.CharacterEllipsis });
            card.Children.Add(new TextBlock { Text = entry.Subtitle, Opacity = 0.7, FontSize = 12, TextTrimming = TextTrimming.CharacterEllipsis });
            var button = new Button { Content = card, Padding = new Thickness(6), ContextFlyout = Menu(entry) };
            button.Click += (_, _) => Open(section.Items, entry);
            shelf.Children.Add(button);
        }
        Content.Items.Add(new ScrollViewer
        {
            Content = shelf,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollMode = ScrollMode.Enabled,
            VerticalScrollMode = ScrollMode.Disabled,
        });
    }

    private void Open(List<Entry> list, Entry entry)
    {
        if (entry.Kind != "track") { _pages.Push(entry); _ = Show(); return; }
        var songs = list.Where(e => e.Kind == "track").ToList();
        _ = PlayList(songs, songs.IndexOf(entry));
    }

    private MenuFlyout? Menu(Entry entry)
    {
        if (entry.Kind != "track") return null;
        var menu = new MenuFlyout();
        menu.Opening += (_, _) =>
        {
            menu.Items.Clear();
            Item("Play next", () => PlayNext(entry));
            Item(IsLiked(entry) ? "Remove from Liked" : "Like", () => _ = Change("like", Engine.Args(entry)));
            foreach (var playlist in _library.Playlists)
            {
                var arguments = Engine.Args(entry);
                arguments["id"] = playlist.Id;
                Item($"Add to {playlist.Name}", () => _ = Change("addToPlaylist", arguments));
            }
        };
        return menu;

        void Item(string text, Action action)
        {
            var item = new MenuFlyoutItem { Text = text };
            item.Click += (_, _) => action();
            menu.Items.Add(item);
        }
    }

    // MARK: actions

    private async Task Change(string method, JsonObject? arguments = null)
    {
        if (await Engine.LibraryCall(method, arguments) is { } library) _library = library;
        LikeButton.IsChecked = Current is { } track && IsLiked(track);
    }

    private bool IsLiked(Entry track) => _library.Liked.Any(e => e.Key == track.Key);

    private async void OnSearch(AutoSuggestBox sender, AutoSuggestBoxQuerySubmittedEventArgs args)
    {
        var text = sender.Text.Trim();
        if (text.Length == 0) return;
        Busy.Visibility = Visibility.Visible;
        var songs = Engine.Search(text);
        var extras = Engine.Sections("find", new JsonObject { ["query"] = text });
        var found = await songs;
        var more = await extras ?? [];
        if (text != sender.Text.Trim()) return;
        (_results, _extras) = (found, more);
        if (_tab != "search") return;
        await Show();
        if (found.Count == 0 && more.Count == 0) Note("Nothing found. Check your connection and sources.");
    }

    private Entry? Current => _index >= 0 && _index < _queue.Count ? _queue[_index] : null;

    private Task PlayList(List<Entry> list, int at)
    {
        _inOrder = [.. list];
        _queue = [.. list];
        ShuffleButton.IsChecked = false;
        return Play(at);
    }

    private void PlayNext(Entry track)
    {
        if (_queue.Count == 0) { _ = PlayList([track], 0); return; }
        _queue.Insert(_index + 1, track);
        _inOrder.Add(track);
    }

    private void OnShuffle(object sender, RoutedEventArgs e)
    {
        if (Current is not { } now) return;
        _queue = ShuffleButton.IsChecked == true ? [now, .. _queue.Where(t => t != now).OrderBy(_ => Random.Shared.Next())] : [.. _inOrder];
        _index = Math.Max(0, _queue.IndexOf(now));
        if (_tab == "queue") _ = Show();
    }

    private async void OnNext(object sender, RoutedEventArgs e) => await Next();
    private async void OnPrevious(object sender, RoutedEventArgs e) => await Previous();

    private async void OnLike(object sender, RoutedEventArgs e)
    {
        if (Current is { } track) await Change("like", Engine.Args(track));
        else LikeButton.IsChecked = false;
    }

    private async Task Next()
    {
        if (_index + 1 < _queue.Count) { await Play(_index + 1); return; }
        if (Current is not { } last) return;
        // The end of the list: carry on with similar songs.
        var more = await Engine.Tracks("more", Engine.Args(last)) ?? [];
        var fresh = more.Where(m => _queue.All(q => q.Key != m.Key)).ToList();
        if (Current?.Key != last.Key || fresh.Count == 0) return;
        _queue.AddRange(fresh);
        _inOrder.AddRange(fresh);
        await Play(_index + 1);
    }

    private async Task Previous()
    {
        if (_index == 0 || _player.PlaybackSession.Position > TimeSpan.FromSeconds(3)) _player.PlaybackSession.Position = TimeSpan.Zero;
        else await Play(_index - 1);
    }

    /// <summary>Adds the song that is leaving to the listening history, if it was really listened to.</summary>
    private void Remember()
    {
        if (_loaded is not { } track) return;
        _loaded = null;
        var ms = (long)_player.PlaybackSession.Position.TotalMilliseconds;
        if (ms <= 5000) return;
        var arguments = Engine.Args(track);
        arguments["ms"] = ms;
        _ = Change("played", arguments);
    }

    private async Task Play(int index)
    {
        if (index < 0 || index >= _queue.Count) return;
        Remember();
        _index = index;
        var track = _queue[index];
        var mine = ++_request;
        _player.Source = null;
        NowTitle.Text = track.Title;
        NowArtist.Text = track.Subtitle;
        LikeButton.IsChecked = IsLiked(track);
        if (_tab is "queue" or "lyrics" && _pages.Count == 0) _ = Show();
        var (stream, error) = await Engine.Stream(track);
        if (mine != _request) return;
        if (stream is null) { NowArtist.Text = error ?? "This song would not play."; return; }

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
            HttpRandomAccessStream ranged;
            try { ranged = await HttpRandomAccessStream.Open(client, uri); }
            catch (Exception) { if (mine == _request) NowArtist.Text = "This song would not play."; return; }
            if (mine != _request) return;
            media = MediaSource.CreateFromStream(ranged, ranged.ContentType);
        }
        var item = new MediaPlaybackItem(media);
        var info = item.GetDisplayProperties();
        info.Type = MediaPlaybackType.Music;
        info.MusicProperties.Title = track.Title;
        info.MusicProperties.Artist = track.Subtitle;
        item.ApplyDisplayProperties(info);
        _player.Source = item;
        _player.Play();
        _loaded = track;
    }
}
