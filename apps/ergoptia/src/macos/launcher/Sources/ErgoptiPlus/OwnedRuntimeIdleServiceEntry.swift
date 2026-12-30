// Sources/ErgoptiPlus/OwnedRuntimeIdleServiceEntry.swift
// One confirmed administrator transaction installs the owned files, the idle Core service and the VirtualHIDDevice daemon job.
import Foundation

/// The result never certifies Console, physical capture, DriverKit approval or full Runtime retirement.
enum OwnedRuntimeIdleServiceEntry {
	enum Result: String {
		case servicesObservedStagingRetired = "files-published-services-observed-staging-retired"
		case filesPublishedServiceCleanupPending = "files-published-service-cleanup-pending"
		case refused, cleanupPending = "cleanup-pending"
	}
	/// The answer of a publication that failed before its files were published. A refusal before the journal
	/// wrote nothing, so there is nothing to roll back: it is a refusal (exit 77), not cleanup pending, which
	/// field report 2026-11-23 read for a plain `refused-destination`.
	/// - Parameters:
	///   - state: The publication's state after the failure.
	///   - rollback: Retires the unpublished files the journal recorded; true when it did.
	/// - Returns: `.refused` when nothing is left behind, `.cleanupPending` otherwise.
	static func unpublishedResult(_ state: OwnedRuntimeFirstInstallOwner.State, rollback: () -> Bool) -> Result {
		state == .refused || rollback() ? .refused : .cleanupPending
	}
	/// What the first install asks of its publication, in the order it asks.
	struct Publication {
		let publish: () throws -> Void
		let state: () -> OwnedRuntimeFirstInstallOwner.State
		let rollback: () -> Bool
		/// The services' provision under the published files; nil when it is not admitted.
		let services: () -> OwnedRuntimeServiceSteps?
		/// Removes this helper's own protected copy.
		let retireStage: () -> Bool
	}
	static func runFirstInstallation(_ site: OwnedRuntimeCoreSite = OwnedRuntimeCoreSite(), place: OwnedRuntimeFirstPublication.Place? = nil) -> Result {
		guard let owner = OwnedRuntimeFirstInstallOwner.acquire(site.helper, place: place) else { return .refused }
		let publication = Publication(publish: owner.publishFirstInstallation, state: owner.snapshot, rollback: owner.rollbackUnpublishedFiles,
			services: { OwnedRuntimeCoreProvisionOwner.acquire(afterPublication: owner, site).map(OwnedRuntimeServiceSteps.init(installing:)) },
			retireStage: { OwnedRuntimeBootstrapStageOwner.acquire(afterPublication: owner, site.helper)?.retire() == true })
		let done = DispatchSemaphore(value: 0)
		var result: Result = .cleanupPending
		DispatchQueue(label: Identifiers.ServiceLabels.macosCore + ".idle-service-install", qos: .userInitiated).async {
			defer { done.signal() }
			result = install(publication)
		}
		done.wait(); return result
	}
	/// Publishes the files, starts both services and removes the helper, and says where it stopped.
	static func install(_ publication: Publication) -> Result {
		var step = "publish"
		do {
			try publication.publish()
			guard publication.state() == .filesPublished else { OwnedRuntimeInstallTrail.note("publish-unsettled"); return .cleanupPending }
			step = "core-provision-acquire"
			guard let services = publication.services() else {
				OwnedRuntimeInstallTrail.note(step + "-refused"); return .filesPublishedServiceCleanupPending
			}
			step = "core-start"
			let retire = try services.startCore()
			// Inside the same custody: the provision's observations are retired only after the daemon job loads.
			step = "vhid-provision"
			try services.startVirtualHID()
			step = "retire"
			guard retire(), publication.retireStage() else {
				OwnedRuntimeInstallTrail.note(step + "-refused"); return .filesPublishedServiceCleanupPending
			}
			return .servicesObservedStagingRetired
		} catch {
			OwnedRuntimeInstallTrail.note(step + "-failed-" + String(describing: error))
			return publication.state() == .filesPublished ? .filesPublishedServiceCleanupPending
				: unpublishedResult(publication.state(), rollback: publication.rollback)
		}
	}
}
