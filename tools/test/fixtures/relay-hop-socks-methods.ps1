# tools/test/fixtures/relay-hop-socks-methods.ps1
# Replays the RFC 1928 method negotiation against the real ErgoptiRelayHop:
# one owned SOCKS peer per case answers a chosen method, and the hop must go
# on only with a method it offered. Prints one JSON line per case.
param([Parameter(Mandatory = $true)][string]$HopPath)
$ErrorActionPreference = 'Stop'
[void][Reflection.Assembly]::LoadFrom($HopPath)
Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Threading;
public sealed class SocksMethodPeer : IDisposable {
    readonly TcpListener listener;
    readonly Thread worker;
    readonly byte answer;
    public string Offered = "", Next = "none";
    public int Port { get { return ((IPEndPoint)listener.LocalEndpoint).Port; } }
    public SocksMethodPeer(byte answer) {
        this.answer = answer;
        listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        worker = new Thread(Serve);
        worker.IsBackground = true;
        worker.Start();
    }
    static byte[] Read(Stream stream, int count) {
        byte[] bytes = new byte[count];
        int offset = 0;
        while (offset < count) {
            int got = stream.Read(bytes, offset, count - offset);
            if (got <= 0) throw new EndOfStreamException();
            offset += got;
        }
        return bytes;
    }
    void Serve() {
        try {
            using (TcpClient client = listener.AcceptTcpClient()) {
                client.ReceiveTimeout = 5000;
                NetworkStream stream = client.GetStream();
                byte[] head = Read(stream, 2);
                Offered = head[0] + ":" + string.Join(",", Read(stream, head[1]));
                stream.Write(new byte[] { 5, answer }, 0, 2);
                int next = stream.ReadByte();
                if (next == 1) {
                    Next = "username";
                    Read(stream, Read(stream, 1)[0]);
                    Read(stream, Read(stream, 1)[0]);
                    stream.Write(new byte[] { 1, 0 }, 0, 2);
                    next = stream.ReadByte();
                }
                if (next == 5) {
                    Next = Next == "username" ? "username,request" : "request";
                    byte[] request = Read(stream, 3);
                    int length = request[2] == 1 ? 4 : request[2] == 4 ? 16 : Read(stream, 1)[0];
                    Read(stream, length + 2);
                    stream.Write(new byte[] { 5, 0, 0, 1, 127, 0, 0, 1, 0, 0 }, 0, 10);
                } else if (next == -1 && Next == "none") Next = "closed";
                else if (next != -1) Next = "unexpected:" + next;
            }
        } catch (Exception error) { Next = "error:" + error.GetType().Name; }
    }
    public void Join() { if (!worker.Join(10000)) Next = "timeout"; }
    public void Dispose() { listener.Stop(); }
}
'@

function Invoke-MethodCase([int]$Answer, $User, $Secret) {
    $peer = [SocksMethodPeer]::new([byte]$Answer)
    try {
        $hop = [ErgoptiRelayHop]::new('socks5h', '127.0.0.1', $peer.Port, $User, $Secret, 5000)
        $hop.Start()
        $client = [Net.Sockets.TcpClient]::new([Net.Sockets.AddressFamily]::InterNetwork)
        try {
            $client.Connect([Net.IPAddress]::Loopback, $hop.Port)
            $stream = $client.GetStream()
            $stream.ReadTimeout = 10000
            $request = [Text.Encoding]::ASCII.GetBytes("CONNECT hop-method.invalid:443 HTTP/1.1`r`nHost: hop-method.invalid:443`r`n`r`n")
            $stream.Write($request, 0, $request.Length)
            $status = [IO.StreamReader]::new($stream, [Text.Encoding]::ASCII).ReadLine()
        } finally { $client.Close() }
        $peer.Join()
        [pscustomobject]@{ answer = $Answer; credentials = ($User -isnot [NullString]); offered = $peer.Offered; next = $peer.Next; status = $status } |
            ConvertTo-Json -Compress
    } finally { $peer.Dispose() }
}

# [NullString]: PowerShell hands $null to a .NET string parameter as "".
foreach ($Answer in @(0, 2, 255)) { Invoke-MethodCase $Answer ([NullString]::Value) ([NullString]::Value) }
foreach ($Answer in @(0, 1, 2, 3, 255)) { Invoke-MethodCase $Answer 'owned' 'fixture' }
# A name over RFC 1929's 255 bytes: the hop offers the method but never sends a
# truncated request.
Invoke-MethodCase 2 ('n' * 300) 'fixture'
