# tools/test/windows_scripts/lib/former_download.ps1

# ==============================================================================
# MODULE: A Web Asked the .NET Way
# DESCRIPTION:
# The requests, the answers and their streams Invoke-ErgoptiUpdaterDownload asks
# of .NET, planned by a case and told in [Web]::Told. This runtime has types of
# the same full names: a name PowerShell is given for a type comes first.
# Dot-sourced after world.ps1, before sharing.ps1 and download.ps1.
# ==============================================================================

Add-Doubles @'
using System; using System.Collections.Generic; using System.IO; using System.Net;
public static class Web {
	public static List<string> Told = new List<string>(); public static List<WebAsked> Asked = new List<WebAsked>(); public static Queue<object> Replies = new Queue<object>(); public static string Fault; public static Action During;
	public static void Clear() { Told.Clear(); Asked.Clear(); Replies.Clear(); Fault = ""; During = null; }
}
public class WebAsked {
	public Uri RequestUri; public bool Given;
	public string Method = "?", UserAgent = "?", ConnectionGroupName = "?"; public bool AllowAutoRedirect = true, UseDefaultCredentials = true, PreAuthenticate = true, KeepAlive = true, Pipelined = true;
	public object Credentials = "mine"; public IWebProxy Proxy = new WebProxy("http://of-windows.example/"); public int Timeout = -1, ReadWriteTimeout = -1;
	public static WebAsked Create(Uri address) { return new WebAsked { RequestUri = address }; }
	public object GetResponse() {
		Web.Asked.Add(this); Web.Told.Add("ask " + RequestUri);
		if (Web.During != null) Web.During();
		var next = Web.Replies.Dequeue(); if (next is Exception) throw (Exception)next; return next;
	}
	public void Abort() { Web.Told.Add("abort"); if (Web.Fault == "abort") throw new InvalidOperationException("no abort"); }
}
public class WebReply : IDisposable {
	public int StatusCode = 200; public WebHeaderCollection Headers = new WebHeaderCollection(); public long ContentLength = 7; public WebBody Body = new WebBody();
	public WebBody GetResponseStream() { return Body; }
	public void Dispose() { Web.Told.Add("answer closed"); if (Web.Fault == "answer") throw new IOException("no close"); }
}
public class WebBody : IDisposable {
	public Queue<string> Parts = new Queue<string>(new[] { "new ", "app" }); public int ReadTimeout; public string Breaks;
	public int Read(byte[] into, int from, int count) {
		Web.Told.Add("read " + from + " " + count + " " + ReadTimeout);
		if (Parts.Count == 0) { if (Breaks != null) throw new WebException(Breaks, null, WebExceptionStatus.ConnectionClosed, null); return 0; }
		// What a buffer holds past the count is no part of the answer.
		for (var at = 0; at < into.Length; at++) into[at] = 63;
		return System.Text.Encoding.ASCII.GetBytes(Parts.Dequeue(), 0, Parts.Count == 0 ? 3 : 4, into, from);
	}
	public void Dispose() { Web.Told.Add("body closed"); if (Web.Fault == "body") throw new IOException("no close"); }
}
[Obsolete] public class WebRefused : HttpWebResponse {
	int status; bool gone; public WebRefused(int code) { status = code; }
	public override HttpStatusCode StatusCode { get { if (gone) throw new ObjectDisposedException("response"); return (HttpStatusCode)status; } }
	protected override void Dispose(bool disposing) { gone = true; Web.Told.Add("refusal closed"); if (Web.Fault == "refusal") throw new IOException("no close"); }
}
'@
[System.Management.Automation.PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')::Add('System.Net.HttpWebRequest', [WebAsked])
