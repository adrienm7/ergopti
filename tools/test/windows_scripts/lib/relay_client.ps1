# tools/test/windows_scripts/lib/relay_client.ps1

# ==============================================================================
# MODULE: A Relay at the Other End of a Connection
# DESCRIPTION:
# The TCP client of ergopti_route_plan.ps1 over a relay that a case plans: whether
# it is reached, what it answers, where it goes silent. What it was asked is in
# [Wire]. Dot-sourced after world.ps1.
# ==============================================================================

Add-Doubles @'
using System;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
public static class Wire {
	/// « reached », « refused » or « silent »: how the relay takes a connection.
	public static string Door;
	public static string Reply;
	/// Whether the relay closes after its reply, or keeps the line open and says no more.
	public static bool Closes;
	public static bool Connected;
	public static List<string> Told = new List<string>();
	public static List<byte> Sent = new List<byte>();
	public static int Open, Reads, ReadLimit, WriteLimit;
	public static void Clear() { Door = "reached"; Reply = ""; Closes = true; Connected = true; Told.Clear(); Sent.Clear(); Open = 0; Reads = 0; ReadLimit = -1; WriteLimit = -1; }
}
public class WireStream {
	int at, silences;
	public int ReadTimeout { set { Wire.ReadLimit = value; } }
	public int WriteTimeout { set { Wire.WriteLimit = value; } }
	public void Write(byte[] bytes, int offset, int count) { Wire.Sent.AddRange(new ArraySegment<byte>(bytes, offset, count)); }
	public int Read(byte[] bytes, int offset, int count) {
		if (offset + count > bytes.Length) throw new ArgumentOutOfRangeException("count");
		Wire.Reads++;
		if (at == Wire.Reply.Length) {
			// A closed line gives nothing for ever: a reader that goes on is stopped.
			if (!Wire.Closes || ++silences > 1) throw new System.IO.IOException("The line is silent.");
			return 0;
		}
		bytes[offset] = (byte)Wire.Reply[at++];
		return 1;
	}
}
public class WireClient : IDisposable {
	class Ticket : IAsyncResult {
		public ManualResetEvent Done = new ManualResetEvent(Wire.Door != "silent");
		public object AsyncState { get { return null; } }
		public WaitHandle AsyncWaitHandle { get { return Done; } }
		public bool CompletedSynchronously { get { return false; } }
		public bool IsCompleted { get { return Done.WaitOne(0); } }
	}
	public WireClient() { Wire.Open++; }
	public bool Connected { get { return Wire.Connected; } }
	public Task ConnectAsync(string host, int port) {
		Wire.Told.Add(host + " " + port);
		if (Wire.Door == "silent") return new TaskCompletionSource<bool>().Task;
		return Wire.Door == "refused" ? Task.FromException(new InvalidOperationException("No one is there.")) : Task.CompletedTask;
	}
	public IAsyncResult BeginConnect(string host, int port, AsyncCallback callback, object state) { Wire.Told.Add(host + " " + port); return new Ticket(); }
	public void EndConnect(IAsyncResult ticket) { if (Wire.Door == "refused") throw new InvalidOperationException("No one is there."); }
	public WireStream GetStream() { return new WireStream(); }
	public void Close() { Wire.Open--; }
	public void Dispose() { Wire.Open--; }
}
'@

function New-Object([string]$TypeName, $ArgumentList) {
	if ($TypeName -eq 'System.Net.Sockets.TcpClient') { return [WireClient]::new() }
	if ($null -eq $ArgumentList) { return , (Microsoft.PowerShell.Utility\New-Object $TypeName) }
	return , (Microsoft.PowerShell.Utility\New-Object $TypeName $ArgumentList)
}
