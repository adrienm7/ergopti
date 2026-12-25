// tools/test/mutation/lib/changelog-strings.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Test Catalogue
 * DESCRIPTION:
 * A catalogue whose templates carry every placeholder, so a test sees what the
 * page substitutes.
 * ==============================================================================
 */

/** The catalogue a page receives; templates carry every placeholder they may use. */
const STRINGS = Object.freeze({
	'updater.channel.main': 'Stable',
	'updater.channel.dev': 'Beta',
	'button.confirm': 'Confirm',
	'button.cancel': 'Cancel',
	'update_check.needs_system': '{tag} needs {requirement}',
	'changelog_window.window_title': 'Versions',
	'changelog_window.loading': 'Loading',
	'changelog_window.open_github': 'View on GitHub',
	'changelog_window.retry': 'Retry',
	'changelog_window.open_releases_page': 'Releases page',
	'changelog_window.subscribed_to': 'You follow {channel}',
	'changelog_window.subscribe': 'Follow {channel}',
	'changelog_window.subscribe_restart': 'Restart for {channel}?',
	'changelog_window.subscribe_failed': 'Refused',
	'changelog_window.error_network': 'E-network',
	'changelog_window.error_parse': 'E-parse',
	'changelog_window.error_timeout': 'E-timeout',
	'changelog_window.error_rate_limited': 'E-rate',
	'changelog_window.no_releases': 'No release',
	'changelog_window.no_notes': 'No notes',
	'changelog_window.badge_prerelease': 'Pre',
	'changelog_window.badge_latest': 'Latest',
	'changelog_window.badge_installed': 'Installed',
	'changelog_window.section_changelog': 'Changes',
	'changelog_window.section_downloads': 'Files',
	'changelog_window.install_release': 'Install',
	'changelog_window.rollback_release': 'Go back',
	'changelog_window.installed_note': 'You run it',
	'changelog_window.install_handoff_note': 'Updater does it',
	'changelog_window.install_handed_off': 'handed {tag} [{path}]',
	'changelog_window.install_backing_up': 'backup {tag} [{path}]',
	'changelog_window.install_downloading': 'download {tag} [{path}]',
	'changelog_window.install_installing': 'installing {tag} [{path}]',
	'changelog_window.install_restarting': 'restarting {tag} [{path}]',
	'changelog_window.install_restart_pending': 'pending {tag} [{path}]',
	'changelog_window.install_restart_now': 'Restart now',
	'changelog_window.install_error_unexpected': 'unexpected {tag} {tag} [{path}]',
	'changelog_window.install_error_disk_full': 'disk full for {tag}',
	'changelog_window.install_backup_kept': 'kept {path} {path}',
	'changelog_window.install_blocked_source_run': 'source run',
	'changelog_window.restore_available': 'saved {tag} {date} [{path}]',
	'changelog_window.restore_running': 'restoring {tag} [{path}]',
	'changelog_window.restore_done': 'restored {tag} [{path}]',
	'changelog_window.restore_error_unexpected': 'restore failed {tag} [{path}]',
	'changelog_window.restore_error_locked': 'locked {tag}',
	'changelog_window.restore_button': 'Restore',
	'network.failure.offline': 'You are offline',
	'network.action.retry': 'Try again',
	'error_dialog.open_log': 'Open log'
});

export { STRINGS };
