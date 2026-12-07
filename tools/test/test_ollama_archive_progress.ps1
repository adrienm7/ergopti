[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$Library)
# install-archive-progress: the runtime download's watcher, run on a real file
# that grows as the native transfer's capture does. No network, no native code.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$t=$null;$e=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($Library,[ref]$t,[ref]$e)
if($e.Count){throw 'Source must parse.'}
foreach($name in @('Start-OllamaArchiveProgress','Stop-OllamaArchiveProgress')) {
	$f=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$false))
	if($f.Count -ne 1){throw ('Actual progress source missing: '+$name)}
	. ([scriptblock]::Create($f[0].Extent.Text))
}
function Require($Value,$Message){if(-not $Value){throw $Message}}
function Get-Lines($Writer){return @($Writer.Text.ToString().Split("`n") | ForEach-Object { $_.TrimEnd("`r") } | Where-Object { $_ -ne '' })}
function Wait-Line($Writer,[string]$Expected) {
	$until=[DateTime]::UtcNow.AddSeconds(5)
	while([DateTime]::UtcNow -lt $until) {
		if((Get-Lines $Writer) -contains $Expected){return}
		Start-Sleep -Milliseconds 10
	}
	throw ('The watcher never printed '+$Expected)
}
function Set-Length([string]$Path,[int64]$Length) {
	$stream=[IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite)
	try{$stream.SetLength($Length)}finally{$stream.Dispose()}
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('ergopti-archive-progress-'+[Guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$passed=0;$failed=0
try {
	foreach($case in @('grows','missing-capture','refused-admission')) {
		$error.Clear()
		$savedError=[Console]::Error
		$errors=[IO.StringWriter]::new()
		try {
			# The helper writes to the console's synchronized writer; the test reads the text under it.
			$text=[IO.StringWriter]::new()
			$writer=@{Text=$text;Sync=[IO.TextWriter]::Synchronized($text)}
			$path=Join-Path $root ($case+'.bin')
			if($case -eq 'grows') {
				[IO.File]::WriteAllBytes($path,[byte[]]@())
				$watcher=Start-OllamaArchiveProgress $path 1000 20 $writer.Sync
				try {
					Wait-Line $writer '{"phase":"transfer","bytes":0,"total":1000}'
					Set-Length $path 300
					Wait-Line $writer '{"phase":"transfer","bytes":300,"total":1000}'
					# A proxy failover or a redirect restarts the capture at zero.
					Set-Length $path 0
					Start-Sleep -Milliseconds 120
					Set-Length $path 450
					Wait-Line $writer '{"phase":"transfer","bytes":450,"total":1000}'
					Set-Length $path 1000
					Wait-Line $writer '{"phase":"transfer","bytes":1000,"total":1000}'
				} finally { Stop-OllamaArchiveProgress $watcher }
				$lines=@(Get-Lines $writer)
				Require ($lines.Count -eq 4) ('One line per higher whole percentage, got: '+($lines -join ' | '))
				$told=-1
				foreach($line in $lines) {
					Require ($line -cmatch '^\{"phase":"transfer","bytes":(\d+),"total":1000\}$') ('Exact transfer line: '+$line)
					$percent=[int]([int64]$Matches[1]*100/1000)
					Require ($percent -gt $told) 'The printed percentage never goes back.'
					$told=$percent
				}
				Require ($told -eq 100) 'The complete capture reaches 100.'
				Start-Sleep -Milliseconds 80
				Require (@(Get-Lines $writer).Count -eq 4) 'Nothing is printed once the watcher stopped.'
			}
			if($case -eq 'missing-capture') {
				[Console]::SetError($errors)
				$watcher=Start-OllamaArchiveProgress $path 1000 20 $writer.Sync
				Start-Sleep -Milliseconds 80
				Stop-OllamaArchiveProgress $watcher
				Require (@(Get-Lines $writer).Count -eq 0) ('An unreadable capture prints no transfer line: '+(@(Get-Lines $writer) -join ' | '))
				Require ($errors.ToString().StartsWith('Archive progress watcher stopped: ')) 'The failed watcher is reported, not hidden.'
			}
			if($case -eq 'refused-admission') {
				$refused=0
				foreach($arguments in @(@($path,0,20),@($path,1000,0),@('relative.bin',1000,20))) {
					try{$null=Start-OllamaArchiveProgress $arguments[0] $arguments[1] $arguments[2] $writer.Sync}catch{$refused++}
				}
				Require ($refused -eq 3) 'A watcher without its capture, size or interval is refused.'
			}
			$passed++;[Console]::Out.WriteLine('PASS '+$case)
		} catch {
			$failed++;[Console]::Out.WriteLine('FAIL '+$case+': '+$_.Exception.Message)
		} finally { [Console]::SetError($savedError) }
	}
} finally { [IO.Directory]::Delete($root,$true) }
[Console]::Out.WriteLine("RESULT passed=$passed failed=$failed")
exit ([int]($failed -gt 0))
