<# :
@echo off
cd /d "%~dp0"
setlocal
echo ---------------------------------------------------------
echo  UE5 C++ Source Generator (JSON Check Enabled)
echo ---------------------------------------------------------
echo.

:: Execute the PowerShell portion of this script
powershell -NoProfile -ExecutionPolicy Bypass -Command "iex ((Get-Content -LiteralPath '%~f0' -Raw))"
pause
exit /b
#>

# ============================================================
#  PowerShell Logic Starts Here
# ============================================================

# 1. Find .uproject file
$CurrentDir = Get-Location
$UProjectFile = Get-ChildItem -Path $CurrentDir -Filter "*.uproject" | Select-Object -First 1

if ($null -eq $UProjectFile) {
    Write-Host "[ERROR] No .uproject file found!" -ForegroundColor Red
    Write-Host "Please run this script from the project root directory."
    exit
}

$ProjectName = $UProjectFile.BaseName
Write-Host "[INFO] Project Name Detected: $ProjectName" -ForegroundColor Cyan

# 2. JSON Safety Check and Module Injection (NEW LOGIC)
try {
    Write-Host "[INFO] Reading and checking $($UProjectFile.Name)..." -ForegroundColor Gray
    
    # Read file content
    $UProjectContent = Get-Content -LiteralPath $UProjectFile.FullName -Raw
    $UProjectObj = ConvertFrom-Json $UProjectContent

    # --- CHECK IF 'Modules' EXISTS ---
    if ($UProjectObj.PSObject.Properties.Name -contains 'Modules') {
        Write-Host "[FATAL ERROR] The field 'Modules' ALREADY EXISTS in $($UProjectFile.Name)!" -ForegroundColor Red
        Write-Host "Safety check failed. Please manually check the file content." -ForegroundColor Red
        exit
    }
    
    # --- ADD MODULES FIELD AND ENTRY ---
    Write-Host "[INFO] 'Modules' field not found. Injecting module entry..." -ForegroundColor Green
    
    # Define the new module entry
    $ModuleEntry = @{
        Name = $ProjectName
        Type = "Runtime"
        LoadingPhase = "Default"
    }
    
    # Add the Modules property (as an array containing the new entry)
    $UProjectObj | Add-Member -MemberType NoteProperty -Name Modules -Value @($ModuleEntry)

    # Re-serialize and save the UProject file
    # Note: Using -Depth 5 to ensure the structure is fully serialized
    $NewContent = $UProjectObj | ConvertTo-Json -Depth 5
    Set-Content -LiteralPath $UProjectFile.FullName -Value $NewContent -Encoding UTF8
    Write-Host "[SUCCESS] .uproject updated with Modules field." -ForegroundColor Green

} catch {
    Write-Host "[ERROR] JSON Parsing failed. File may be corrupted." -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit
}


# 3. Create Directory Structure
$SourceDir = Join-Path $CurrentDir "Source"
$ModuleDir = Join-Path $SourceDir $ProjectName

if (!(Test-Path $SourceDir)) { New-Item -ItemType Directory -Path $SourceDir | Out-Null }
if (!(Test-Path $ModuleDir)) { New-Item -ItemType Directory -Path $ModuleDir | Out-Null }


# 4. Define File Contents (Using Here-Strings)
# ... (File content definitions are omitted for brevity, they remain unchanged from the previous version)

# --- Target.cs ---
$TargetCSContent = @"
using UnrealBuildTool;
using System.Collections.Generic;

public class ${ProjectName}Target : TargetRules
{
	public ${ProjectName}Target(TargetInfo Target) : base(Target)
	{
		Type = TargetType.Game;
		DefaultBuildSettings = BuildSettingsVersion.V4;
		IncludeOrderVersion = EngineIncludeOrderVersion.Unreal5_3;
		ExtraModuleNames.Add("${ProjectName}");
	}
}
"@

# --- Editor.Target.cs ---
$EditorTargetCSContent = @"
using UnrealBuildTool;
using System.Collections.Generic;

public class ${ProjectName}EditorTarget : TargetRules
{
	public ${ProjectName}EditorTarget( TargetInfo Target) : base(Target)
	{
		Type = TargetType.Editor;
		DefaultBuildSettings = BuildSettingsVersion.V4;
		IncludeOrderVersion = EngineIncludeOrderVersion.Unreal5_3;
		ExtraModuleNames.Add("${ProjectName}");
	}
}
"@

# --- Build.cs ---
$BuildCSContent = @"
using UnrealBuildTool;

public class ${ProjectName} : ModuleRules
{
	public ${ProjectName}(ReadOnlyTargetRules Target) : base(Target)
	{
		PCHUsage = PCHUsageMode.UseExplicitOrSharedPCHs;
	
		PublicDependencyModuleNames.AddRange(new string[] { "Core", "CoreUObject", "Engine", "InputCore" });
	}
}
"@

# --- Header .h ---
$HeaderContent = @"
#pragma once

#include "CoreMinimal.h"
"@

# --- Source .cpp ---
$CppContent = @"
#include "${ProjectName}.h"
#include "Modules/ModuleManager.h"

IMPLEMENT_PRIMARY_GAME_MODULE( FDefaultGameModuleImpl, ${ProjectName}, "${ProjectName}" );
"@


# 5. Write Files (Force UTF8)
function Write-UEFile {
    param($Path, $Content)
    [System.IO.File]::WriteAllText($Path, $Content, [System.Text.Encoding]::UTF8)
    Write-Host "  [OK] Created: $Path" -ForegroundColor Gray
}

try {
    Write-UEFile -Path (Join-Path $SourceDir "${ProjectName}.Target.cs") -Content $TargetCSContent
    Write-UEFile -Path (Join-Path $SourceDir "${ProjectName}Editor.Target.cs") -Content $EditorTargetCSContent
    Write-UEFile -Path (Join-Path $ModuleDir "${ProjectName}.Build.cs") -Content $BuildCSContent
    Write-UEFile -Path (Join-Path $ModuleDir "${ProjectName}.h") -Content $HeaderContent
    Write-UEFile -Path (Join-Path $ModuleDir "${ProjectName}.cpp") -Content $CppContent
    
    Write-Host "`n[SUCCESS] All source files generated!" -ForegroundColor Green
    
    # 6. Show Instructions for UBT
    $EnginePath = "C:\Program Files\Epic Games\UE_5.3\Engine\Binaries\DotNET\UnrealBuildTool\UnrealBuildTool.exe"
    $ProjPath = "$CurrentDir\$ProjectName.uproject"
    
    Write-Host "`n=======================================================" -ForegroundColor Yellow
    Write-Host "NEXT STEP: Generate Visual Studio project files as usual
    Write-Host "=======================================================" -ForegroundColor Yellow
}
catch {
    Write-Host "[FATAL ERROR] Failed to write files or unexpected error: $_" -ForegroundColor Red
}