# tools/test/windows_scripts/lib/planned_clock.ps1

# ==============================================================================
# MODULE: A Clock a Case Plans
# DESCRIPTION:
# The stopwatch of a shipped script, which reads what [Clock]::Plan was given, one
# time for each look; the last one stays. Dot-sourced after world.ps1.
# ==============================================================================

Add-Doubles @'
using System.Collections.Generic;
public static class Clock {
	static Queue<long> times = new Queue<long>(new long[] { 0 });
	public static void Plan(params long[] given) { times = new Queue<long>(given); }
	public static long Look() { return times.Count > 1 ? times.Dequeue() : times.Peek(); }
}
namespace Diagnostics {
	public class Stopwatch { public static Stopwatch StartNew() { return new Stopwatch(); } public long ElapsedMilliseconds { get { return Clock.Look(); } } }
}
'@
