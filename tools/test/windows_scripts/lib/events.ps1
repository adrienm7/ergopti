# tools/test/windows_scripts/lib/events.ps1

# ==============================================================================
# MODULE: The Driver a Worker Outlives
# DESCRIPTION:
# The named events the driver shares with a worker that replaces or removes the
# application, and the driver itself, which does what [Desk]::Driver says and
# whose end the worker waits for. Dot-sourced after world.ps1.
#
# FEATURES & RATIONALE:
# 1. The driver ends only once the worker has answered, and notes what the folder
#    held at that moment: nothing may have moved before.
# ==============================================================================

Add-Doubles @'
using System;
using System.Collections.Generic;
using System.Threading;
using Microsoft.Win32.SafeHandles;
public static class Desk {
	public static Dictionary<string, Threading.EventWaitHandle> Named = new Dictionary<string, Threading.EventWaitHandle>();
	public static Dictionary<long, System.Threading.EventWaitHandle> Ended = new Dictionary<long, System.Threading.EventWaitHandle>();
	public static List<string> Owned = new List<string>(), Told = new List<string>();
	/// The handles a worker replaced by that of a process, which it must close.
	public static List<SafeWaitHandle> Replaced = new List<SafeWaitHandle>();
	public static Func<string> Look = () => "";
	public static string Seen;
	/// What the driver does: « commit », « final » and « end » when it goes on, less one where it stops.
	public static string Driver;
	public static int Open;
	/// How long each wait may last, in the order they were asked.
	public static List<int> Limits = new List<int>();
	static Thread ending;
	/// Waits for the driver, which a refused run leaves behind.
	public static void Finish() { if (ending != null) ending.Join(); ending = null; }
	public static void Clear() { Named.Clear(); Ended.Clear(); Owned.Clear(); Told.Clear(); Replaced.Clear(); Limits.Clear(); Seen = null; Driver = "commit final end"; Open = 0; }
	/// A file names the type it finds when it is parsed: only a script parsed later gets the double by its name.
	public static void Create(string name) { new Threading.EventWaitHandle(false, EventResetMode.AutoReset, name); }
	public static void EndLater(long handle) {
		ending = new Thread(() => { Thread.Sleep(25); Seen = Look(); Ended[handle].Set(); });
		ending.Start();
	}
	public static void Answer(string name) {
		if (name == "ready" || name == "ack") Told.Add(name);
		if (Driver.Contains("deaf-" + name)) return;
		if (name == "ready") {
			if (Driver.Contains("commit")) Named["commit"].Set(); else Ended[41].Set();
		} else if (name == "ack") {
			if (Driver.Contains("final")) { Named["final"].Set(); EndLater(41); } else Ended[41].Set();
		}
	}
}
namespace Threading {
	/// The handles of one wait, each a real one: only the limit is noted.
	public class WaitHandle {
		System.Threading.WaitHandle one;
		public static implicit operator WaitHandle(System.Threading.EventWaitHandle handle) { return new WaitHandle { one = handle }; }
		public static int WaitAny(WaitHandle[] handles) { return WaitAny(handles, -1); }
		public static int WaitAny(WaitHandle[] handles, int limit) { Desk.Limits.Add(limit); return System.Threading.WaitHandle.WaitAny(Array.ConvertAll(handles, handle => handle.one), limit); }
	}
	public class EventWaitHandle : System.Threading.EventWaitHandle {
		string name;
		bool closed;
		public EventWaitHandle(bool initial, EventResetMode mode) : base(initial, mode) { Desk.Open++; }
		public EventWaitHandle(bool initial, EventResetMode mode, string named) : base(initial, mode) {
			if (Desk.Driver.Contains("no-event") && named.Length > 10) throw new UnauthorizedAccessException("No more events.");
			name = named; Desk.Named[named] = this; Desk.Open++; }
		public static new EventWaitHandle OpenExisting(string named) {
			if (!Desk.Named.ContainsKey(named)) throw new WaitHandleCannotBeOpenedException("No event is named " + named + ".");
			return Desk.Named[named];
		}
		public override bool WaitOne(int limit) { Desk.Limits.Add(limit); return base.WaitOne(limit); }
		public new bool Set() { bool done = base.Set(); Desk.Answer(name); return done && !Desk.Driver.Contains("deaf-" + name); }
		public new SafeWaitHandle SafeWaitHandle {
			get { return base.SafeWaitHandle; }
			set {
				// The number of a process, never a handle of this system: it must not be closed as one.
				long number = value.DangerousGetHandle().ToInt64();
				var owns = typeof(SafeWaitHandle).BaseType.BaseType.GetField("_ownsHandle", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Instance);
				Desk.Owned.Add(number + (owns != null && (bool)owns.GetValue(value) ? " owned" : " borrowed"));
				value.SetHandleAsInvalid();
				Desk.Replaced.Add(base.SafeWaitHandle);
				base.SafeWaitHandle = Desk.Ended[number].SafeWaitHandle;
			}
		}
		protected override void Dispose(bool disposing) { if (disposing && !closed) { closed = true; Desk.Open--; } base.Dispose(disposing); }
	}
}
'@
