// windows/platform/script_native/script_assemblies/ergopti_relay_hop.cs

// Compiled at build time into ergopti_relay_hop.dll ({tools.build}/windows/build_windows_script_assemblies.ps1);
// ergopti_network_routes.ps1 loads it instead of compiling C# at run time.

using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Security.Authentication;
using System.Text;
using System.Threading;

public sealed class ErgoptiRelayHop {
    private const int HeadLimit = 16384;
    private const int BufferBytes = 65536;
    private const int TcpTableOwnerPidAll = 5;
    private const int AddressFamilyIpv4 = 2;
    private const uint LoopbackAddress = 0x0100007F;
    private const string Refused = "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
    private const string NotAllowed = "HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
    private const string Established = "HTTP/1.1 200 Connection established\r\n\r\n";

    private const byte SocksVersion = 5;
    private const byte SocksNoAuth = 0;
    private const byte SocksUsername = 2;

    private readonly string scheme, relayHost, user, password;
    private readonly int relayPort, timeoutMs;
    private readonly byte[] usernameRequest;
    private TcpListener listener;

    public int Port { get; private set; }

    public ErgoptiRelayHop(string scheme, string relayHost, int relayPort, string user, string password, int timeoutMs) {
        this.scheme = scheme; this.relayHost = relayHost; this.relayPort = relayPort;
        this.user = user; this.password = password; this.timeoutMs = timeoutMs;
        usernameRequest = UsernameRequest(user, password);
    }

    public void Start() {
        listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        Port = ((IPEndPoint)listener.LocalEndpoint).Port;
        Thread accept = new Thread(AcceptLoop);
        accept.IsBackground = true;
        accept.Start();
    }

    private void AcceptLoop() {
        while (true) {
            TcpClient client;
            try { client = listener.AcceptTcpClient(); } catch (SocketException) { return; } catch (ObjectDisposedException) { return; }
            Thread serve = new Thread(() => Serve(client));
            serve.IsBackground = true;
            serve.Start();
        }
    }

    [DllImport("iphlpapi.dll")]
    private static extern uint GetExtendedTcpTable(IntPtr table, ref int size, bool sorted, int family, int tableClass, int reserved);

    private static int NetworkPort(int value) { return ((value & 0xFF) << 8) | ((value >> 8) & 0xFF); }

    // The row of the peer's own socket names the process that connected.
    private bool PeerIsThisProcess(int peerPort) {
        int size = 0;
        GetExtendedTcpTable(IntPtr.Zero, ref size, false, AddressFamilyIpv4, TcpTableOwnerPidAll, 0);
        IntPtr table = Marshal.AllocHGlobal(size);
        try {
            if (GetExtendedTcpTable(table, ref size, false, AddressFamilyIpv4, TcpTableOwnerPidAll, 0) != 0) return false;
            int rows = Marshal.ReadInt32(table);
            int self = Process.GetCurrentProcess().Id;
            for (int row = 0; row < rows; row++) {
                int offset = 4 + row * 24;
                if ((uint)Marshal.ReadInt32(table, offset + 4) != LoopbackAddress) continue;
                if (NetworkPort(Marshal.ReadInt32(table, offset + 8)) != peerPort) continue;
                if (NetworkPort(Marshal.ReadInt32(table, offset + 16)) != Port) continue;
                return Marshal.ReadInt32(table, offset + 20) == self;
            }
            return false;
        } finally { Marshal.FreeHGlobal(table); }
    }

    private static void Write(Stream stream, string text) {
        byte[] bytes = Encoding.ASCII.GetBytes(text);
        stream.Write(bytes, 0, bytes.Length);
    }

    // One byte at a time: nothing after the head may be consumed.
    private static string ReadHead(Stream stream) {
        StringBuilder head = new StringBuilder();
        while (head.Length < HeadLimit) {
            int value = stream.ReadByte();
            if (value < 0) return null;
            head.Append((char)value);
            int length = head.Length;
            if (length >= 4 && head[length - 4] == '\r' && head[length - 3] == '\n' && head[length - 2] == '\r' && head[length - 1] == '\n')
                return head.ToString();
        }
        return null;
    }

    private static void SplitAuthority(string authority, out string host, out int port) {
        int colon = authority.LastIndexOf(':');
        host = authority.Substring(0, colon).Trim('[', ']');
        port = int.Parse(authority.Substring(colon + 1));
    }

    private bool ConnectThroughHttp(Stream stream, string authority) {
        StringBuilder request = new StringBuilder("CONNECT " + authority + " HTTP/1.1\r\nHost: " + authority + "\r\n");
        if (user != null) {
            string token = Convert.ToBase64String(Encoding.UTF8.GetBytes(user + ":" + password));
            request.Append("Proxy-Authorization: Basic " + token + "\r\n");
        }
        request.Append("\r\n");
        Write(stream, request.ToString());
        string head = ReadHead(stream);
        return head != null && (head.StartsWith("HTTP/1.1 200") || head.StartsWith("HTTP/1.0 200"));
    }

    private static byte[] ReadExact(Stream stream, int count) {
        byte[] data = new byte[count];
        int done = 0;
        while (done < count) {
            int read = stream.Read(data, done, count - done);
            if (read <= 0) throw new IOException("closed");
            done += read;
        }
        return data;
    }

    private static void Send(Stream stream, byte[] data) { stream.Write(data, 0, data.Length); }

    // The RFC 1929 username request for the configured credentials, built once
    // from the hop's own settings: null without credentials, or when a part
    // exceeds the protocol's 255 bytes, so no proxy answer can ever make the
    // hop build or send one it was not configured with.
    private static byte[] UsernameRequest(string name, string secretText) {
        if (name == null || secretText == null) return null;
        byte[] nameBytes = Encoding.UTF8.GetBytes(name), secretBytes = Encoding.UTF8.GetBytes(secretText);
        if (nameBytes.Length > 255 || secretBytes.Length > 255) return null;
        MemoryStream frame = new MemoryStream();
        frame.WriteByte(1); frame.WriteByte((byte)nameBytes.Length); frame.Write(nameBytes, 0, nameBytes.Length);
        frame.WriteByte((byte)secretBytes.Length); frame.Write(secretBytes, 0, secretBytes.Length);
        return frame.ToArray();
    }

    // RFC 1928 with the username method of RFC 1929. The hop offers "no
    // authentication", plus the username method when it holds credentials;
    // the proxy must pick one of the offered methods (RFC 1928 section 3), so
    // any other answer, 0xFF ("no acceptable method") included, is refused
    // before anything else is sent.
    private bool ConnectThroughSocks(Stream stream, string authority) {
        byte[] offered = user != null ? new byte[] { SocksNoAuth, SocksUsername } : new byte[] { SocksNoAuth };
        MemoryStream greeting = new MemoryStream();
        greeting.WriteByte(SocksVersion); greeting.WriteByte((byte)offered.Length); greeting.Write(offered, 0, offered.Length);
        Send(stream, greeting.ToArray());
        byte[] chosen = ReadExact(stream, 2);
        if (chosen[0] != SocksVersion || Array.IndexOf(offered, chosen[1]) < 0) return false;
        if (chosen[1] == SocksUsername) {
            if (usernameRequest == null) return false;
            Send(stream, usernameRequest);
            if (ReadExact(stream, 2)[1] != 0) return false;
        }
        string host; int port;
        SplitAuthority(authority, out host, out port);
        MemoryStream request = new MemoryStream();
        request.WriteByte(5); request.WriteByte(1); request.WriteByte(0);
        IPAddress address;
        if (!IPAddress.TryParse(host, out address) && scheme != "socks5h") address = Dns.GetHostAddresses(host)[0];
        if (address != null) {
            byte[] raw = address.GetAddressBytes();
            request.WriteByte(raw.Length == 4 ? (byte)1 : (byte)4);
            request.Write(raw, 0, raw.Length);
        } else {
            byte[] name = Encoding.ASCII.GetBytes(host);
            if (name.Length > 255) return false;
            request.WriteByte(3); request.WriteByte((byte)name.Length); request.Write(name, 0, name.Length);
        }
        request.WriteByte((byte)(port >> 8)); request.WriteByte((byte)(port & 0xFF));
        Send(stream, request.ToArray());
        byte[] reply = ReadExact(stream, 4);
        if (reply[0] != 5 || reply[1] != 0) return false;
        if (reply[3] == 1) ReadExact(stream, 6);
        else if (reply[3] == 4) ReadExact(stream, 18);
        else if (reply[3] == 3) ReadExact(stream, ReadExact(stream, 1)[0] + 2);
        else return false;
        return true;
    }

    // Forward proxies need an absolute-form HTTP target. The hop owns the
    // upstream credential header, so a caller cannot duplicate or replace it.
    private string ForwardHead(string head) {
        StringBuilder request = new StringBuilder();
        foreach (string line in head.Split(new string[] { "\r\n" }, StringSplitOptions.None)) {
            if (line.Length == 0) break;
            if (line.StartsWith("Proxy-Authorization:", StringComparison.OrdinalIgnoreCase)) continue;
            request.Append(line).Append("\r\n");
        }
        if (user != null) {
            string token = Convert.ToBase64String(Encoding.UTF8.GetBytes(user + ":" + password));
            request.Append("Proxy-Authorization: Basic " + token + "\r\n");
        }
        return request.Append("\r\n").ToString();
    }

    private Stream Dial(TcpClient relay, string authority, bool tunnel) {
        IAsyncResult connect = relay.BeginConnect(relayHost, relayPort, null, null);
        if (!connect.AsyncWaitHandle.WaitOne(timeoutMs)) return null;
        relay.EndConnect(connect);
        relay.ReceiveTimeout = timeoutMs;
        relay.SendTimeout = timeoutMs;
        Stream stream = relay.GetStream();
        if (scheme == "https") {
            SslStream secure = new SslStream(stream, false);
            secure.AuthenticateAsClient(relayHost, null, SslProtocols.Tls12, false);
            stream = secure;
        }
        bool open = scheme.StartsWith("socks") ? ConnectThroughSocks(stream, authority) : (!tunnel || ConnectThroughHttp(stream, authority));
        if (!open) return null;
        relay.ReceiveTimeout = 0;
        relay.SendTimeout = 0;
        return stream;
    }

    private static void Copy(Stream from, Stream to, TcpClient first, TcpClient second) {
        byte[] buffer = new byte[BufferBytes];
        try {
            int read;
            while ((read = from.Read(buffer, 0, buffer.Length)) > 0) { to.Write(buffer, 0, read); to.Flush(); }
        } catch (IOException) { } catch (ObjectDisposedException) { }
        first.Close();
        second.Close();
    }

    private void Serve(TcpClient client) {
        TcpClient relay = null;
        try {
            if (!PeerIsThisProcess(((IPEndPoint)client.Client.RemoteEndPoint).Port)) return;
            client.ReceiveTimeout = timeoutMs;
            client.SendTimeout = timeoutMs;
            NetworkStream local = client.GetStream();
            string head = ReadHead(local);
            if (head == null) return;
            string[] line = head.Substring(0, head.IndexOf("\r\n", StringComparison.Ordinal)).Split(' ');
            if (line.Length != 3) { Write(local, NotAllowed); return; }
            string authority, replay = null;
            bool tunnel = true;
            if (line[0] == "CONNECT") {
                authority = line[1];
            } else if (line[1].StartsWith("http://", StringComparison.OrdinalIgnoreCase)) {
                Uri target = new Uri(line[1]);
                // IPv6 punctuation cannot identify an explicit destination port.
                // Build one canonical authority from the URI's separate fields.
                string targetHost = target.IdnHost.Trim('[', ']');
                if (target.HostNameType == UriHostNameType.IPv6) targetHost = "[" + targetHost + "]";
                authority = targetHost + ":" + target.Port.ToString(System.Globalization.CultureInfo.InvariantCulture);
                // HTTP proxies forward plaintext HTTP without CONNECT. SOCKS
                // still establishes a destination tunnel carrying origin form.
                tunnel = scheme.StartsWith("socks");
                replay = tunnel
                    ? line[0] + " " + target.PathAndQuery + " " + line[2] + head.Substring(head.IndexOf("\r\n", StringComparison.Ordinal))
                    : ForwardHead(head);
            } else { Write(local, NotAllowed); return; }
            if (authority.LastIndexOf(':') < 1) { Write(local, Refused); return; }
            // Literal hosts select their own family. DNS keeps both supported
            // families available without adding a synchronous lookup here.
            IPAddress relayAddress;
            bool literal = IPAddress.TryParse(relayHost, out relayAddress);
            AddressFamily family = literal ? relayAddress.AddressFamily
                : (Socket.OSSupportsIPv6 ? AddressFamily.InterNetworkV6 : AddressFamily.InterNetwork);
            relay = new TcpClient(family);
            if (!literal && family == AddressFamily.InterNetworkV6) relay.Client.DualMode = true;
            Stream remote = Dial(relay, authority, tunnel);
            if (remote == null) { Write(local, Refused); return; }
            if (replay == null) Write(local, Established); else Write(remote, replay);
            client.ReceiveTimeout = 0;
            client.SendTimeout = 0;
            Thread upstream = new Thread(() => Copy(local, remote, client, relay));
            upstream.IsBackground = true;
            upstream.Start();
            Copy(remote, local, client, relay);
        } catch (Exception) {
            // The client sees a closed connection. Exception text may name the relay.
            try { Write(client.GetStream(), Refused); } catch (Exception) { }
        } finally {
            client.Close();
            if (relay != null) relay.Close();
        }
    }
}
