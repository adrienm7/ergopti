# tools/test/windows_scripts/test_screen_vision_unread.ps1

# ==============================================================================
# MODULE: A Text Windows Fails to Read
# DESCRIPTION:
# ergopti_screen_vision_worker.ps1 over a recognition that starts and then fails:
# that is never told as a screen without text. On its own, since a script keeps
# the types it was first read with.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
# The engine below is compiled against the doubles, so they need a file.
if (-not $env:ERGOPTI_COMPILED_DOUBLES) { $env:ERGOPTI_COMPILED_DOUBLES = $World.Root }
. (Join-Path $PSScriptRoot 'lib/vision.ps1')
$Doubles = ('See' -as [type]).Assembly.Location
Microsoft.PowerShell.Utility\Add-Type -IgnoreWarnings -ReferencedAssemblies $Doubles, 'System.Threading.Thread' -TypeDefinition @'
using System; using System.Threading; using Windows.Foundation; using Windows.Media.Ocr;
public class FailingEngine {
	public static uint MaxImageDimension { get { return 100; } }
	public static FailingEngine TryCreateFromUserProfileLanguages() { return new FailingEngine(); }
	public IAsyncOperation<OcrResult> RecognizeAsync(Windows.Graphics.Imaging.SoftwareBitmap bitmap) {
		// Late enough to fail while the worker waits for it.
		return new Later<OcrResult> { Make = () => { Thread.Sleep(300); throw new InvalidOperationException("no text"); } };
	}
}
'@
# A name PowerShell is given for a type comes before any type of that name.
[System.Management.Automation.PSObject].Assembly.GetType('System.Management.Automation.TypeAccelerators')::Add('Windows.Media.Ocr.OcrEngine', ('FailingEngine' -as [type]))

Test-Case 'a recognition that fails is said, not taken for an empty screen' {
	$Failed = @{ ok = $false; reason = 'ocr_failed' }
	foreach ($Request in @{ op = 'ocr'; source = 'a' }, @{ op = 'scan'; window_id = 3; options = @{}; templates = @(); ocr = @{} }) {
		[See]::Clear()
		Assert-Equal @((Ask-Worker $Request), @([See]::Told | Where-Object { $_ -eq 'stream closed' }).Count) @($Failed, 1) $Request.op
	}
}

Complete-Test
