[CmdletBinding()]
param(
    [string]$ScanRoot = 'C:\',
    [string]$OutputPath = (Join-Path (Get-Location) 'disk-space-report.json'),
    [ValidateRange(0,1048576)][double]$MinFolderMB = 50,
    [ValidateRange(0,1048576)][double]$LargeFileMB = 256
)
$ErrorActionPreference = 'Stop'
$scanRootItem = Get-Item -LiteralPath $ScanRoot -Force
if (-not $scanRootItem.PSIsContainer) { throw 'ScanRoot must be a directory.' }
if (($scanRootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'ScanRoot is a reparse point; scan its intended physical target explicitly.' }
$scanResolved = $scanRootItem.FullName
$scanReportPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
$scanReportParent = [IO.Path]::GetDirectoryName($scanReportPath)
if (-not (Test-Path -LiteralPath $scanReportParent -PathType Container)) { throw 'Output directory must already exist.' }

if (-not ('CDriveMetadataInventory' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Collections.Generic;
public class CDriveFolderStat { public string Path; public long Bytes; public long DirectBytes; }
public class CDriveFileStat { public string Path; public long Bytes; }
public class CDriveMetadataInventory {
    public List<CDriveFolderStat> Folders = new List<CDriveFolderStat>();
    public List<CDriveFileStat> LargeFiles = new List<CDriveFileStat>();
    public List<string> ErrorExamples = new List<string>();
    public long FilesScanned, LinksSkipped, Errors;
    public long LargeFileThreshold;
    private void Error(string path, Exception e) {
        Errors++;
        if (ErrorExamples.Count < 100) ErrorExamples.Add(path + ": " + e.GetType().Name);
    }
    public long Scan(string path) {
        long total = 0, direct = 0;
        try {
            foreach (string file in Directory.GetFiles(path)) {
                try {
                    FileInfo info = new FileInfo(file);
                    if ((info.Attributes & FileAttributes.ReparsePoint) != 0) { LinksSkipped++; continue; }
                    long size = info.Length;
                    total += size; direct += size; FilesScanned++;
                    if (size >= LargeFileThreshold) LargeFiles.Add(new CDriveFileStat { Path=file, Bytes=size });
                } catch (Exception e) { Error(file,e); }
            }
        } catch (Exception e) { Error(path,e); }
        try {
            foreach (string child in Directory.GetDirectories(path)) {
                try {
                    if ((File.GetAttributes(child) & FileAttributes.ReparsePoint) != 0) { LinksSkipped++; continue; }
                    total += Scan(child);
                } catch (Exception e) { Error(child,e); }
            }
        } catch (Exception e) { Error(path,e); }
        Folders.Add(new CDriveFolderStat { Path=path, Bytes=total, DirectBytes=direct });
        return total;
    }
}
'@
}

$scanVolume = $null
$scanVolumeError = $null
try {
    $scanDrive = New-Object IO.DriveInfo([IO.Path]::GetPathRoot($scanResolved))
    if (-not $scanDrive.IsReady) { throw 'Volume is not ready.' }
    $scanVolume = [pscustomobject]@{Path=$scanDrive.Name;CapacityBytes=$scanDrive.TotalSize;FreeBytes=$scanDrive.TotalFreeSpace;UsedBytes=($scanDrive.TotalSize-$scanDrive.TotalFreeSpace)}
} catch { $scanVolumeError = $_.Exception.Message }

$scanStarted = Get-Date -Format o
$scanInventory = New-Object CDriveMetadataInventory
$scanInventory.LargeFileThreshold = [long]($LargeFileMB * 1MB)
$scanTotal = $scanInventory.Scan($scanResolved)
$scanRows = @($scanInventory.Folders | Sort-Object Bytes -Descending)
$scanImmediateRows = @($scanRows | Where-Object {[string]::Equals([IO.Path]::GetDirectoryName($_.Path),$scanResolved.TrimEnd('\'),[StringComparison]::OrdinalIgnoreCase) -or [string]::Equals([IO.Path]::GetDirectoryName($_.Path),$scanResolved,[StringComparison]::OrdinalIgnoreCase)})
$scanReport = [pscustomobject]@{
    Started=$scanStarted
    Completed=(Get-Date -Format o)
    ScanRoot=$scanResolved
    VolumeAtStart=$scanVolume
    VolumeReadError=$scanVolumeError
    LogicalBytes=$scanTotal
    RootFolders=$scanImmediateRows
    Folders=@($scanRows | Where-Object {$_.Bytes -ge $MinFolderMB * 1MB})
    LargeFiles=@($scanInventory.LargeFiles | Sort-Object Bytes -Descending)
    FilesScanned=$scanInventory.FilesScanned
    LinksSkipped=$scanInventory.LinksSkipped
    ReadErrors=$scanInventory.Errors
    ErrorExamples=@($scanInventory.ErrorExamples)
    Note='Read-only metadata scan. Logical lengths may double-count hard links and differ from allocated or reclaimable space. Reparse points skipped. Inaccessible paths are incomplete, not empty.'
}
$scanReport | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $scanReportPath -Encoding UTF8
$scanImmediateRows | Select-Object Path,@{Name='LogicalGiB';Expression={[math]::Round($_.Bytes/1GB,2)}} | Format-Table -AutoSize
[pscustomobject]@{Report=$scanReportPath;FilesScanned=$scanInventory.FilesScanned;ReadErrors=$scanInventory.Errors;LinksSkipped=$scanInventory.LinksSkipped;FreeGiB=if($null -ne $scanVolume){[math]::Round($scanVolume.FreeBytes/1GB,2)}else{$null};VolumeReadError=$scanVolumeError} | Format-List
