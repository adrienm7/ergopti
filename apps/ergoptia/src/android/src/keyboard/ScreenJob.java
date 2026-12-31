package keyboard;

import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;

/**
 * Asks Android for the time in each application a few times a day, whatever happened to the keyboard in between: Android
 * keeps its own notes for some days, so a job that some phones delay or skip loses nothing.
 */
public final class ScreenJob extends JobService {

	private static final int ID = 1; // system-api: the number of the only job of this application

	/** Asks for the job when the permission is given and none is waiting. */
	static void plan(Context c) {
		JobScheduler jobs = c.getSystemService(JobScheduler.class);
		if (!ScreenLog.allowed(c)) jobs.cancel(ID);
		else if (jobs.getPendingJob(ID) == null) jobs.schedule(
			new JobInfo.Builder(ID, new ComponentName(c, ScreenJob.class))
				.setPeriodic(Shared.ScreenTime.JOB_MS)
				.setRequiresBatteryNotLow(true)
				.build()
		);
	}

	/** When the keyboard last asked, since it started. */
	private static long asked;

	/** The keyboard shows, which it does many times a minute: Android is asked again after a while only. */
	static void shown(Context c, long now) {
		if (Math.abs(now - asked) < Shared.ScreenTime.READ_MS) return;
		asked = now;
		soon(c, null);
	}

	/** Reads away from the keys, then calls back; nothing when a reading is recent or not allowed. */
	static void soon(final Context c, final Runnable then) {
		new Thread("screen time") {
			@Override
			public void run() {
				plan(c);
				long now = System.currentTimeMillis();
				if (ScreenLog.allowed(c) && ScreenLog.due(c, now)) ScreenLog.read(c, now);
				if (then != null) then.run();
			}
		}.start();
	}

	@Override
	public boolean onStartJob(final JobParameters p) {
		soon(
			this,
			new Runnable() {
				public void run() {
					jobFinished(p, false);
				}
			}
		);
		return true;
	}

	@Override
	public boolean onStopJob(JobParameters p) {
		return false;
	}
}
