using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Foundation;
using Windows.Storage.Streams;
using Windows.Web.Http;
using HttpClient = Windows.Web.Http.HttpClient;
using HttpCompletionOption = Windows.Web.Http.HttpCompletionOption;
using HttpMethod = Windows.Web.Http.HttpMethod;
using HttpRequestMessage = Windows.Web.Http.HttpRequestMessage;
using HttpResponseMessage = Windows.Web.Http.HttpResponseMessage;

namespace Laydio;

/// <summary>A seekable view of a web address that sends the stream's own headers, which the system player cannot add itself.</summary>
public sealed class HttpRandomAccessStream : IRandomAccessStreamWithContentType
{
    private readonly HttpClient _client;
    private readonly Uri _uri;
    private ulong _position;

    private HttpRandomAccessStream(HttpClient client, Uri uri) { _client = client; _uri = uri; }

    public string ContentType { get; private set; } = "audio/mp4";
    public ulong Size { get; set; }
    public ulong Position => _position;
    public bool CanRead => true;
    public bool CanWrite => false;

    public static async Task<HttpRandomAccessStream> Open(HttpClient client, Uri uri)
    {
        var stream = new HttpRandomAccessStream(client, uri);
        var response = await stream.Request(0, 1);
        stream.Size = response.Content.Headers.ContentRange?.Length ?? response.Content.Headers.ContentLength ?? 0;
        stream.ContentType = response.Content.Headers.ContentType?.MediaType ?? "audio/mp4";
        return stream;
    }

    private async Task<HttpResponseMessage> Request(ulong from, ulong count)
    {
        var request = new HttpRequestMessage(HttpMethod.Get, _uri);
        request.Headers.TryAppendWithoutValidation("Range", $"bytes={from}-{from + count - 1}");
        var response = await _client.SendRequestAsync(request, HttpCompletionOption.ResponseHeadersRead);
        response.EnsureSuccessStatusCode();
        return response;
    }

    public IAsyncOperationWithProgress<IBuffer, uint> ReadAsync(IBuffer buffer, uint count, InputStreamOptions options) =>
        AsyncInfo.Run<IBuffer, uint>(async (cancel, _) =>
        {
            if (Size > 0 && _position >= Size) { buffer.Length = 0; return buffer; }
            var wanted = Size > 0 ? Math.Min(count, Size - _position) : count;
            var response = await Request(_position, wanted);
            var read = await response.Content.ReadAsBufferAsync().AsTask(cancel);
            var length = Math.Min(read.Length, count);
            read.CopyTo(0, buffer, 0, length);
            buffer.Length = length;
            _position += length;
            return buffer;
        });

    public void Seek(ulong position) => _position = position;
    public IInputStream GetInputStreamAt(ulong position) { var copy = (HttpRandomAccessStream)CloneStream(); copy.Seek(position); return copy; }
    public IRandomAccessStream CloneStream() => new HttpRandomAccessStream(_client, _uri) { Size = Size, ContentType = ContentType };
    public IOutputStream GetOutputStreamAt(ulong position) => throw new NotSupportedException();
    public IAsyncOperation<bool> FlushAsync() => throw new NotSupportedException();
    public IAsyncOperationWithProgress<uint, uint> WriteAsync(IBuffer buffer) => throw new NotSupportedException();
    public void Dispose() { }
}
