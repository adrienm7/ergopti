package keyboard;

import java.nio.file.Paths;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import jdk.jfr.consumer.RecordedEvent;
import jdk.jfr.consumer.RecordedFrame;
import jdk.jfr.consumer.RecordedStackTrace;
import jdk.jfr.consumer.RecordingFile;

/**
 * Reads what the recorder of Java saw during the benchmark (« npm run bench:android -- --where ») and tells, for each of
 * its steps, which lines of the keyboard allocate and which ones take the time. Both are samples: a share under one
 * percent says nothing.
 *
 * USAGE: Where (recording) (how many lines for each step)
 */
public final class Where {

	private static final double PERCENT = 100;
	private static final String BENCH = "keyboard.Bench",
		PAGES = "keyboard.Pages";

	private Where() {}

	/** What the samples of one step weigh, by line and by every method above it. */
	private static final class Step {

		final Map<String, Long> lines = new HashMap<String, Long>(),
			methods = new HashMap<String, Long>();
		long all;

		void add(RecordedStackTrace trace, long weight) {
			String own = "(Android and Java)";
			Set<String> above = new HashSet<String>();
			boolean found = false;
			for (RecordedFrame f : trace.getFrames()) {
				String type = f.getMethod().getType().getName(),
					name = type + "." + f.getMethod().getName();
				if (bench(type)) break;
				if (!type.startsWith("keyboard.") && !type.startsWith("ergopti.")) continue;
				if (!found) own = name + ":" + f.getLineNumber();
				found = true;
				above.add(name);
			}
			all += weight;
			lines.merge(own, weight, Long::sum);
			for (String name : above) methods.merge(name, weight, Long::sum);
		}

		void print(String title, int most) {
			System.out.println("\n" + title);
			list(lines, most);
			System.out.println("  with what they call:");
			list(methods, most);
		}

		private void list(Map<String, Long> of, int most) {
			of.entrySet()
				.stream()
				.sorted((a, b) -> Long.compare(b.getValue(), a.getValue()))
				.limit(most)
				.forEach(e -> System.out.printf("  %5.1f %%  %s%n", (PERCENT * e.getValue()) / all, e.getKey()));
		}
	}

	private static boolean bench(String type) {
		return type.startsWith(BENCH) || type.startsWith(PAGES);
	}

	/** The step of the benchmark a sample belongs to: its outermost method under the test itself; null for another thread. */
	private static String step(RecordedStackTrace trace) {
		String last = null;
		for (RecordedFrame f : trace.getFrames()) {
			String type = f.getMethod().getType().getName(),
				name = f.getMethod().getName();
			if (
				bench(type) &&
				type.indexOf('$') < 0 &&
				!name.equals("measure") &&
				!name.startsWith("lambda") &&
				!name.equals("step")
			) last = type.substring(type.indexOf('.') + 1) + "." + name;
		}
		return last;
	}

	public static void main(String[] a) throws Exception {
		Map<String, Step> steps = new TreeMap<String, Step>();
		try (RecordingFile file = new RecordingFile(Paths.get(a[0]))) {
			while (file.hasMoreEvents()) {
				RecordedEvent e = file.readEvent();
				boolean made = e.getEventType().getName().equals("jdk.ObjectAllocationSample");
				RecordedStackTrace trace = e.getStackTrace();
				String step = trace == null ? null : step(trace);
				if (step == null) continue;
				steps
					.computeIfAbsent(step + (made ? ": what allocates" : ": what takes the time"), k -> new Step())
					.add(trace, made ? e.getLong("weight") : 1);
			}
		}
		for (Map.Entry<String, Step> s : steps.entrySet()) s.getValue().print(s.getKey(), Integer.parseInt(a[1]));
	}
}
