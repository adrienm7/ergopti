// apps/ergoptia/src/ios/src/core/Battery.swift

/// When the keyboard does less to spare the battery.
public enum Battery {
	/// The share left that is low, when nothing charges it; Android tells the user at the same one.
	private static let low: Float = 0.15

	/// - Parameter level: The share left, below 0 when iOS does not tell.
	public static func isLow(level: Float, isPlugged: Bool) -> Bool { level >= 0 && level <= low && !isPlugged }
}
