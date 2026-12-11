<#
.SYNOPSIS
    DigiCert TLM Agent Certificate Processing Script (PFX Format) - Azure App Proxy Upload
.DESCRIPTION
    Processes certificate data delivered by the DigiCert TLM Agent (PFX format) and
    uploads the certificate to an Entra ID Application Proxy (onPremisesPublishing)
    via Microsoft Graph.

    This script is built on the standard AWR post-enrollment template. It receives all
    certificate data from the TLM Agent through the DC1_POST_SCRIPT_DATA environment
    variable (Base64-encoded JSON) and is therefore invoked NON-INTERACTIVELY.

    IMPORTANT: Do NOT add a param() block to this script. The TLM Agent does not pass
    named PowerShell parameters; a [Parameter(Mandatory)] declaration will cause the
    agent run to fail (or hang) during parameter binding, before any log line is written,
    even though the same script runs fine when launched by hand. Target/connection values
    are supplied through the documented AWR arguments.
.NOTES
    Legal Notice (version January 1, 2026)
    Copyright © 2026 DigiCert. All rights reserved.
    DigiCert and its logo are registered trademarks of DigiCert, Inc.
    Other names may be trademarks of their respective owners.

    For the purposes of this Legal Notice, "DigiCert" refers to:
    - DigiCert, Inc., if you are located in the United States;
    - DigiCert Ireland Limited, if you are located outside of the United States or Japan;
    - DigiCert Japan G.K., if you are located in Japan.

    The software described in this notice is provided by DigiCert and distributed under licenses
    restricting its use, copying, distribution, and decompilation or reverse engineering.
    No part of the software may be reproduced in any form by any means without prior written authorization
    of DigiCert and its licensors, if any.

    Use of the software is subject to the terms and conditions of your agreement with DigiCert, including
    any dispute resolution and applicable law provisions. The terms set out herein are supplemental to
    your agreement and, in the event of conflict, these terms control.

    THE SOFTWARE IS PROVIDED "AS IS" AND ALL EXPRESS OR IMPLIED CONDITIONS, REPRESENTATIONS AND WARRANTIES,
    INCLUDING ANY IMPLIED WARRANTY OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE OR NON-INFRINGEMENT,
    ARE DISCLAIMED, EXCEPT TO THE EXTENT THAT SUCH DISCLAIMERS ARE HELD TO BE LEGALLY INVALID.

    Export Regulation: The software and related technical data and services (collectively "Controlled Technology")
    are subject to the import and export laws of the United States, specifically the U.S. Export Administration
    Regulations (EAR), and the laws of any country where Controlled Technology is imported or re-exported.

    US Government Restricted Rights: The software is provided with "Restricted Rights," Use, duplication, or
    disclosure by the U.S. Government is subject to restrictions as set forth in subparagraph (c)(1)(ii) of the
    Rights in Technical Data and Computer Software clause at DFARS 252.227-7013,
    subparagraphs (c)(1) and (2) of the Commercial Computer Software—Restricted Rights at 48 CFR 52.227-19,
    as applicable, and the Technical Data - Commercial Items clause at DFARS 252.227-7015 (Nov 1995) and any successor regulations.
    The contractor/manufacturer is DIGICERT, INC.
#>

# The Microsoft.Graph module exposes a very large number of functions/variables.
# On Windows PowerShell 5.1 this can exceed the default runspace limits when the
# module is imported, so raise them before anything else runs.
$MaximumFunctionCount = 32768
$MaximumVariableCount = 32768

# ============================================================================
# CONFIGURATION
# ============================================================================
$LEGAL_NOTICE_ACCEPT = "false"   # Set to "true" to accept the legal notice and proceed with execution
$LOGFILE             = "C:\Program Files\DigiCert\TLM Agent\log\azure-app-proxy.log"
$SCRIPT_VERSION      = "1.3.0"

# Dry-run mode:
#   "true"  = do NOT call Microsoft Graph. Instead, log the exact Graph operations
#             (cmdlets, parameters, and payload shape) that WOULD have been executed.
#             Secrets, the PFX password, and the raw PFX bytes are never written out.
#   "false" = execute the Graph operations for real.
$DRY_RUN = "false"

# ---- Azure / Entra ID configuration ----------------------------------------
# Authentication values are read from the JSON args array:
#   ARGUMENT_1 = APP_PROXY_OBJECT_ID (all authentication modes)
#   ManagedIdentity: ARGUMENT_2 = AZURE_MANAGED_IDENTITY_CLIENT_ID (optional)
#   ClientSecret: ARGUMENT_2 = AZURE_TENANT_ID, ARGUMENT_3 = AZURE_CONNECTION_APPID,
#                 ARGUMENT_4 = AZURE_CLIENT_SECRET
#   Certificate: ARGUMENT_2 = AZURE_TENANT_ID, ARGUMENT_3 = AZURE_CONNECTION_APPID,
#                ARGUMENT_4 = AZURE_CERT_THUMBPRINT
#   ENV_NAME is an exact, case-sensitive value: Global, USGov, USGovDoD, China, or Custom
#   Custom ENV_NAME: ARGUMENT_5 = Graph endpoint, ARGUMENT_6 = login endpoint

# Authentication mode: "ClientSecret" (default), "ManagedIdentity", or "Certificate".
$AZURE_AUTH_MODE = "ClientSecret"
# Supported ENV_NAME values (exact, case-sensitive): Global, USGov, USGovDoD, China, Custom
$ENV_NAME = "Global"

# For Certificate mode, install the app certificate in the TLM Agent service
# account's CurrentUser\My store or LocalMachine\My, with private-key access.
# Supply its thumbprint as ARGUMENT_4; the thumbprint is not logged.

# ============================================================================
# FUNCTIONS
# ============================================================================
function Write-LogMessage {
    param([string]$Message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "[$timestamp] $Message" | Add-Content -Path $LOGFILE -Encoding UTF8
}

# ============================================================================
# START
# ============================================================================
Write-LogMessage "=========================================="
Write-LogMessage "Starting DC1_POST_SCRIPT_DATA extraction script (PFX format) - Azure App Proxy Upload"
Write-LogMessage "=========================================="

# Check legal notice acceptance
Write-LogMessage "Checking legal notice acceptance..."
if ($LEGAL_NOTICE_ACCEPT -ne "true") {
    Write-LogMessage "ERROR: Legal notice not accepted. Set LEGAL_NOTICE_ACCEPT=`"true`" to proceed."
    Write-LogMessage "Script execution terminated due to legal notice non-acceptance."
    Write-LogMessage "=========================================="
    exit 1
} else {
    Write-LogMessage "Legal notice accepted, proceeding with script execution."
}

# ============================================================================
# READ AND DECODE TLM AGENT DATA
# ============================================================================
Write-LogMessage "Checking DC1_POST_SCRIPT_DATA environment variable..."
$CERT_INFO = $env:DC1_POST_SCRIPT_DATA

if ([string]::IsNullOrEmpty($CERT_INFO)) {
    Write-LogMessage "ERROR: DC1_POST_SCRIPT_DATA environment variable is not set"
    exit 1
} else {
    Write-LogMessage "DC1_POST_SCRIPT_DATA is set (length: $($CERT_INFO.Length) characters)"
}

# Decode JSON string from Base64
try {
    $JSON_BYTES  = [System.Convert]::FromBase64String($CERT_INFO)
    $JSON_STRING = [System.Text.Encoding]::UTF8.GetString($JSON_BYTES)
    Write-LogMessage "JSON_STRING decoded successfully"
} catch {
    Write-LogMessage "ERROR: Failed to decode Base64: $_"
    exit 1
}

# The decoded payload can contain the PFX password and AWR values; do not log it.
Write-LogMessage "Decoded TLM agent JSON successfully; payload contents omitted from log."

# Parse JSON
try {
    $JSON_OBJECT = $JSON_STRING | ConvertFrom-Json
    Write-LogMessage "JSON parsed successfully"
} catch {
    Write-LogMessage "ERROR: Failed to parse JSON: $_"
    exit 1
}

# ============================================================================
# EXTRACT ARGUMENTS FROM JSON (AWR Parameters 1-15)
# ============================================================================
# Read AWR arguments directly from the JSON array. The argument mapping depends
# on the selected authentication mode; see the CONFIGURATION comments above.
Write-LogMessage "Extracting arguments from JSON..."

$ARGUMENT_1 = ""; $ARGUMENT_2 = ""; $ARGUMENT_3 = ""; $ARGUMENT_4 = ""; $ARGUMENT_5 = ""
$ARGUMENT_6 = ""; $ARGUMENT_7 = ""; $ARGUMENT_8 = ""; $ARGUMENT_9 = ""; $ARGUMENT_10 = ""
$ARGUMENT_11 = ""; $ARGUMENT_12 = ""; $ARGUMENT_13 = ""; $ARGUMENT_14 = ""; $ARGUMENT_15 = ""

$ARGS_ARRAY = @()
if ($null -ne $JSON_OBJECT.args) {
    $ARGS_ARRAY = @($JSON_OBJECT.args)
    Write-LogMessage "AWR args received: count=$($ARGS_ARRAY.Count)"

    for ($i = 0; $i -lt [Math]::Min($ARGS_ARRAY.Count, 15); $i++) {
        $value = [string]$ARGS_ARRAY[$i]
        Set-Variable -Name "ARGUMENT_$($i + 1)" -Value $value
    }
}

$APP_PROXY_OBJECT_ID = $ARGUMENT_1.Trim()
if ($AZURE_AUTH_MODE -eq "ManagedIdentity") {
    $AZURE_MANAGED_IDENTITY_CLIENT_ID = $ARGUMENT_2.Trim()
} elseif ($AZURE_AUTH_MODE -eq "ClientSecret") {
    $AZURE_TENANT_ID = $ARGUMENT_2.Trim()
    $AZURE_CONNECTION_APPID = $ARGUMENT_3.Trim()
    $AZURE_CLIENT_SECRET = $ARGUMENT_4
} elseif ($AZURE_AUTH_MODE -eq "Certificate") {
    $AZURE_TENANT_ID = $ARGUMENT_2.Trim()
    $AZURE_CONNECTION_APPID = $ARGUMENT_3.Trim()
    $AZURE_CERT_THUMBPRINT = $ARGUMENT_4 -replace '\s', ''
}

switch -Exact -CaseSensitive ($ENV_NAME) {
    "Global" {
        $ENV_NAME = "Global"
        $LOGIN_ENDPOINT = "https://login.microsoftonline.com"
        $GRAPH_ENDPOINT = "https://graph.microsoft.com"
        break
    }
    "USGov" {
        $ENV_NAME = "USGov"
        $LOGIN_ENDPOINT = "https://login.microsoftonline.us"
        $GRAPH_ENDPOINT = "https://graph.microsoft.us"
        break
    }
    "USGovDoD" {
        $ENV_NAME = "USGovDoD"
        $LOGIN_ENDPOINT = "https://login.microsoftonline.us"
        $GRAPH_ENDPOINT = "https://dod-graph.microsoft.us"
        break
    }
    "China" {
        $ENV_NAME = "China"
        $LOGIN_ENDPOINT = "https://login.chinacloudapi.cn"
        $GRAPH_ENDPOINT = "https://microsoftgraph.chinacloudapi.cn"
        break
    }
    "Custom" {
        $ENV_NAME = "Custom"
        if ($ARGS_ARRAY.Count -lt 6) {
            Write-LogMessage "ERROR: Custom ENV_NAME requires ARGUMENT_5 (Graph endpoint) and ARGUMENT_6 (login endpoint)."
            exit 1
        }
        $GRAPH_ENDPOINT = $ARGUMENT_5.Trim()
        $LOGIN_ENDPOINT = $ARGUMENT_6.Trim()
        break
    }
    default {
        Write-LogMessage "ERROR: Unsupported ENV_NAME '$ENV_NAME'. Use Global, USGov, USGovDoD, China, or Custom."
        exit 1
    }
}

$GRAPH_ENDPOINT = $GRAPH_ENDPOINT.TrimEnd("/")
$LOGIN_ENDPOINT = $LOGIN_ENDPOINT.TrimEnd("/")
foreach ($endpoint in @(
    @{ Name = "Graph endpoint"; Value = $GRAPH_ENDPOINT },
    @{ Name = "Login endpoint"; Value = $LOGIN_ENDPOINT }
)) {
    $parsedEndpoint = $null
    if (-not [uri]::TryCreate($endpoint.Value, [System.UriKind]::Absolute, [ref]$parsedEndpoint) -or
        $parsedEndpoint.Scheme -ne "https" -or
        -not [string]::IsNullOrEmpty($parsedEndpoint.UserInfo) -or
        -not [string]::IsNullOrEmpty($parsedEndpoint.Query) -or
        -not [string]::IsNullOrEmpty($parsedEndpoint.Fragment)) {
        Write-LogMessage "ERROR: $($endpoint.Name) '$($endpoint.Value)' must be a valid HTTPS base URL without user info, query, or fragment."
        exit 1
    }
}

$GRAPH_ENVIRONMENT_NAME = $ENV_NAME
if ($ENV_NAME -eq "Custom") {
    $hashAlgorithm = [System.Security.Cryptography.SHA256]::Create()
    try {
        $environmentHash = [System.BitConverter]::ToString(
            $hashAlgorithm.ComputeHash([System.Text.Encoding]::UTF8.GetBytes("$LOGIN_ENDPOINT`n$GRAPH_ENDPOINT"))
        ).Replace("-", "").Substring(0, 16)
    } finally {
        $hashAlgorithm.Dispose()
    }
    # Keep distinct custom endpoint pairs registered as separate environments.
    $GRAPH_ENVIRONMENT_NAME = "TLMCustom$environmentHash"
}

# Log resolved configuration
Write-LogMessage "Configuration:"
Write-LogMessage "  LEGAL_NOTICE_ACCEPT : $LEGAL_NOTICE_ACCEPT"
Write-LogMessage "  DRY_RUN             : $DRY_RUN"
Write-LogMessage "  LOGFILE             : $LOGFILE"
Write-LogMessage "  AZURE_AUTH_MODE     : $AZURE_AUTH_MODE"
Write-LogMessage "  ENV_NAME            : $ENV_NAME"
Write-LogMessage "  LOGIN_ENDPOINT      : $LOGIN_ENDPOINT"
Write-LogMessage "  GRAPH_ENDPOINT      : $GRAPH_ENDPOINT"
Write-LogMessage "  APP_PROXY_OBJECT_ID : $APP_PROXY_OBJECT_ID"
if ($AZURE_AUTH_MODE -eq "ClientSecret") {
    Write-LogMessage "  AZURE_TENANT_ID     : $AZURE_TENANT_ID"
    Write-LogMessage "  CONNECTION_APPID    : $AZURE_CONNECTION_APPID"
    if (-not [string]::IsNullOrEmpty($AZURE_CLIENT_SECRET)) {
        Write-LogMessage "  CLIENT_SECRET       : Configured (value not logged)"
    } else {
        Write-LogMessage "  CLIENT_SECRET       : NOT configured"
    }
} elseif ($AZURE_AUTH_MODE -eq "ManagedIdentity") {
    if ([string]::IsNullOrEmpty($AZURE_MANAGED_IDENTITY_CLIENT_ID)) {
        Write-LogMessage "  MANAGED_IDENTITY    : System-assigned"
    } else {
        Write-LogMessage "  MANAGED_IDENTITY    : User-assigned"
        Write-LogMessage "  MANAGED_IDENTITY_CLIENT_ID : $AZURE_MANAGED_IDENTITY_CLIENT_ID"
    }
} elseif ($AZURE_AUTH_MODE -eq "Certificate") {
    Write-LogMessage "  AZURE_TENANT_ID     : $AZURE_TENANT_ID"
    Write-LogMessage "  CONNECTION_APPID    : $AZURE_CONNECTION_APPID"
    if (-not [string]::IsNullOrEmpty($AZURE_CERT_THUMBPRINT)) {
        Write-LogMessage "  CERTIFICATE        : Configured (thumbprint not logged)"
    } else {
        Write-LogMessage "  CERTIFICATE        : NOT configured"
    }
}

# ============================================================================
# EXTRACT CERTIFICATE DETAILS FROM JSON
# ============================================================================
# Extract cert folder
$CERT_FOLDER = $JSON_OBJECT.certfolder
Write-LogMessage "Extracted CERT_FOLDER: $CERT_FOLDER"

# Extract the .pfx / .p12 file name
$PFX_FILE = ""
if ($JSON_OBJECT.files) {
    $PFX_FILE = $JSON_OBJECT.files | Where-Object { $_ -match '\.pfx$|\.p12$' } | Select-Object -First 1
}
Write-LogMessage "Extracted PFX_FILE: $PFX_FILE"

# Extract the PFX password from JSON (check common field names)
$PFX_PASSWORD = ""
if     ($JSON_OBJECT.password)           { $PFX_PASSWORD = $JSON_OBJECT.password }
elseif ($JSON_OBJECT.pfx_password)       { $PFX_PASSWORD = $JSON_OBJECT.pfx_password }
elseif ($JSON_OBJECT.keystore_password)  { $PFX_PASSWORD = $JSON_OBJECT.keystore_password }
elseif ($JSON_OBJECT.passphrase)         { $PFX_PASSWORD = $JSON_OBJECT.passphrase }

if ([string]::IsNullOrEmpty($PFX_PASSWORD)) {
    Write-LogMessage "ERROR: No PFX password found in JSON"
    exit 1
} else {
    Write-LogMessage "PFX password extracted from JSON; value not logged."
}

# Construct full PFX path
$PFX_FILE_PATH = Join-Path -Path $CERT_FOLDER -ChildPath $PFX_FILE
$FILES_ARRAY   = $JSON_OBJECT.files -join ','

# ============================================================================
# EXTRACTION SUMMARY
# ============================================================================
Write-LogMessage "=========================================="
Write-LogMessage "EXTRACTION SUMMARY:"
Write-LogMessage "=========================================="
Write-LogMessage "  Certificate folder : $CERT_FOLDER"
Write-LogMessage "  PFX file           : $PFX_FILE"
Write-LogMessage "  PFX file path      : $PFX_FILE_PATH"
Write-LogMessage "  All files in array : $FILES_ARRAY"
Write-LogMessage "=========================================="

# ============================================================================
# VALIDATE PFX AND CAPTURE CERTIFICATE DETAILS
# ============================================================================
if (-not (Test-Path $PFX_FILE_PATH)) {
    Write-LogMessage "ERROR: PFX file not found: $PFX_FILE_PATH"
    exit 1
}

$CERT_SERIAL     = ""
$CERT_THUMBPRINT = ""
try {
    $securePwd = ConvertTo-SecureString -String $PFX_PASSWORD -Force -AsPlainText
    $pfxCert   = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($PFX_FILE_PATH, $securePwd)

    Write-LogMessage "PFX file validated successfully"
    Write-LogMessage "=========================================="
    Write-LogMessage "Certificate Details:"
    Write-LogMessage "  Subject             : $($pfxCert.Subject)"
    Write-LogMessage "  Issuer              : $($pfxCert.Issuer)"
    Write-LogMessage "  Serial Number       : $($pfxCert.SerialNumber)"
    Write-LogMessage "  Thumbprint          : $($pfxCert.Thumbprint)"
    Write-LogMessage "  Valid From          : $($pfxCert.NotBefore)"
    Write-LogMessage "  Valid To            : $($pfxCert.NotAfter)"
    Write-LogMessage "  Signature Algorithm : $($pfxCert.SignatureAlgorithm.FriendlyName)"
    Write-LogMessage "  Has Private Key     : $($pfxCert.HasPrivateKey)"
    Write-LogMessage "=========================================="

    # Capture for post-upload verification
    $CERT_SERIAL     = $pfxCert.SerialNumber
    $CERT_THUMBPRINT = $pfxCert.Thumbprint

    $pfxCert.Dispose()
} catch {
    Write-LogMessage "ERROR: Failed to validate PFX file: $_"
    exit 1
}

# ============================================================================
# CUSTOM SCRIPT SECTION - AZURE APP PROXY UPLOAD
# ============================================================================
#
# Available variables for custom logic:
#   $CERT_FOLDER      - Folder path where certificates are stored
#   $PFX_FILE         - PFX/P12 filename only
#   $PFX_FILE_PATH    - Full path to the PFX/P12 file
#   $PFX_PASSWORD     - Password for the PFX/P12 file
#   $CERT_SERIAL      - Serial number of the validated certificate
#   $CERT_THUMBPRINT  - Thumbprint of the validated certificate
#   $ARGUMENT_1..15   - AWR parameters read from the JSON args array
#   $JSON_STRING      - Complete decoded JSON string
#   $JSON_OBJECT      - Parsed JSON object
#
# Configuration values:
#   $AZURE_TENANT_ID, $AZURE_CONNECTION_APPID, $AZURE_CLIENT_SECRET,
#   $AZURE_CERT_THUMBPRINT, $APP_PROXY_OBJECT_ID
#   $ENV_NAME, $LOGIN_ENDPOINT, $GRAPH_ENDPOINT
#
# Utility:
#   Write-LogMessage "text" - timestamped log entry
# ============================================================================

Write-LogMessage "=========================================="
Write-LogMessage "Starting Azure App Proxy certificate upload..."
Write-LogMessage "=========================================="

# --- Validate required configuration before attempting any Graph call --------
if ($AZURE_AUTH_MODE -notin @("ClientSecret", "ManagedIdentity", "Certificate")) {
    Write-LogMessage "ERROR: Unsupported AZURE_AUTH_MODE '$AZURE_AUTH_MODE'. Use 'ClientSecret', 'ManagedIdentity', or 'Certificate'."
    exit 1
}

$missingConfig = @()
if ($AZURE_AUTH_MODE -in @("ClientSecret", "Certificate")) {
    if ([string]::IsNullOrEmpty($AZURE_TENANT_ID))        { $missingConfig += "AZURE_TENANT_ID" }
    if ([string]::IsNullOrEmpty($AZURE_CONNECTION_APPID)) { $missingConfig += "AZURE_CONNECTION_APPID" }
}
if ($AZURE_AUTH_MODE -eq "ClientSecret") {
    if ([string]::IsNullOrEmpty($AZURE_CLIENT_SECRET))    { $missingConfig += "AZURE_CLIENT_SECRET" }
} elseif ($AZURE_AUTH_MODE -eq "Certificate") {
    if ([string]::IsNullOrEmpty($AZURE_CERT_THUMBPRINT))  { $missingConfig += "AZURE_CERT_THUMBPRINT" }
}
if ([string]::IsNullOrEmpty($APP_PROXY_OBJECT_ID))    { $missingConfig += "APP_PROXY_OBJECT_ID" }

if ($missingConfig.Count -gt 0) {
    if ($DRY_RUN -eq "true") {
        # In dry run we still want to preview the intended operations, so a missing
        # value is only a warning here rather than a hard stop.
        Write-LogMessage "WARNING (dry run): Missing configuration value(s): $($missingConfig -join ', ')"
        Write-LogMessage "Continuing dry run so the intended Graph operations can still be previewed."
    } else {
        Write-LogMessage "ERROR: Missing required configuration value(s): $($missingConfig -join ', ')"
        Write-LogMessage "Provide these through the JSON args array as documented in the CONFIGURATION section."
        exit 1
    }
}

# --- Build the onPremisesPublishing update body ------------------------------
# This is a local, side-effect-free operation and is done the same way in both
# dry-run and live mode. The Graph body requires the PFX bytes (Base64) and the
# PFX password in plaintext; $PFX_PASSWORD is already plaintext from the TLM JSON,
# so it is used directly - no SecureString round-trip is needed.
# Reading the file here also confirms, during a dry run, that the PFX is readable
# and reports the resulting payload size.
Write-LogMessage "Preparing certificate payload for App Proxy update..."
Write-LogMessage "  Target App Object ID : $APP_PROXY_OBJECT_ID"
Write-LogMessage "  PFX Path             : $PFX_FILE_PATH"

$pfxBytes  = [System.IO.File]::ReadAllBytes($PFX_FILE_PATH)
$pfxBase64 = [System.Convert]::ToBase64String($pfxBytes)

$params = @{
    onPremisesPublishing = @{
        verifiedCustomDomainKeyCredential = @{
            type  = "X509CertAndPassword"
            value = $pfxBase64
        }
        verifiedCustomDomainPasswordCredential = @{
            value = $PFX_PASSWORD
        }
    }
}

$verifyUri = "$GRAPH_ENDPOINT/beta/applications/$APP_PROXY_OBJECT_ID/onPremisesPublishing"

try {
    if ($DRY_RUN -eq "true") {
        # ====================================================================
        # DRY RUN - log the intended Graph operations, execute nothing
        # ====================================================================
        Write-LogMessage "=========================================="
        Write-LogMessage "DRY RUN ENABLED - no Microsoft Graph calls will be made."
        Write-LogMessage "The following operations WOULD have been executed:"
        Write-LogMessage "=========================================="
        Write-LogMessage "[DRY RUN] Import-Module Microsoft.Graph"
        if ($AZURE_AUTH_MODE -eq "ManagedIdentity") {
            if ([string]::IsNullOrEmpty($AZURE_MANAGED_IDENTITY_CLIENT_ID)) {
                Write-LogMessage "[DRY RUN] Connect-MgGraph -Identity -Environment '$GRAPH_ENVIRONMENT_NAME' -NoWelcome"
            } else {
                Write-LogMessage "[DRY RUN] Connect-MgGraph -Identity -ClientId '$AZURE_MANAGED_IDENTITY_CLIENT_ID' -Environment '$GRAPH_ENVIRONMENT_NAME' -NoWelcome"
            }
        } elseif ($AZURE_AUTH_MODE -eq "Certificate") {
            Write-LogMessage "[DRY RUN] Connect-MgGraph -ClientId '$AZURE_CONNECTION_APPID' -TenantId '$AZURE_TENANT_ID' -CertificateThumbprint <configured, not logged> -Environment '$GRAPH_ENVIRONMENT_NAME' -NoWelcome"
        } else {
            Write-LogMessage "[DRY RUN] Connect-MgGraph -TenantId '$AZURE_TENANT_ID' ``"
            Write-LogMessage "[DRY RUN]     -ClientSecretCredential <PSCredential UserName='$AZURE_CONNECTION_APPID' Password=*** (client secret, not logged)> ``"
            Write-LogMessage "[DRY RUN]     -Environment '$GRAPH_ENVIRONMENT_NAME' -NoWelcome"
        }
        Write-LogMessage "[DRY RUN] Update-MgApplication -ApplicationId '$APP_PROXY_OBJECT_ID' -BodyParameter <payload>"
        Write-LogMessage "[DRY RUN]     payload.onPremisesPublishing.verifiedCustomDomainKeyCredential.type      = X509CertAndPassword"
        Write-LogMessage "[DRY RUN]     payload.onPremisesPublishing.verifiedCustomDomainKeyCredential.value     = <Base64 PFX: $($pfxBytes.Length) bytes / $($pfxBase64.Length) Base64 chars> (value not logged)"
        Write-LogMessage "[DRY RUN]     payload.onPremisesPublishing.verifiedCustomDomainPasswordCredential.value = *** (PFX password, not logged)"
        Write-LogMessage "[DRY RUN] Invoke-MgGraphRequest -Method GET -Uri '$verifyUri'"
        Write-LogMessage "[DRY RUN] Disconnect-MgGraph"
        Write-LogMessage "=========================================="
        Write-LogMessage "DRY RUN complete - no changes were made to Azure App Proxy."
    }
    else {
        # ====================================================================
        # LIVE RUN - execute the Graph operations
        # ====================================================================

        $secureSecret = $null
        if ($AZURE_AUTH_MODE -eq "ClientSecret") {
            # --- Build the client-secret credential for Graph authentication -----
            $secureSecret           = ConvertTo-SecureString -String $AZURE_CLIENT_SECRET -AsPlainText -Force
            $ClientSecretCredential = New-Object System.Management.Automation.PSCredential($AZURE_CONNECTION_APPID, $secureSecret)
        }

        # --- Import the Microsoft Graph module -------------------------------
        # NOTE: The TLM Agent runs as LocalSystem (or a dedicated service account).
        # Install Microsoft.Graph with -Scope AllUsers so it is visible to that
        # identity; a CurrentUser-scoped install under an interactive profile will
        # NOT be found here and this import will fail.
        Write-LogMessage "Importing Microsoft.Graph module..."
        Import-Module Microsoft.Graph.Authentication -ErrorAction Stop
        Import-Module Microsoft.Graph.Applications -ErrorAction Stop
        Write-LogMessage "Microsoft.Graph module imported successfully"

        if ($ENV_NAME -eq "Custom") {
            $registeredEnvironment = Get-MgEnvironment -ErrorAction Stop |
                Where-Object { $_.Name -eq $GRAPH_ENVIRONMENT_NAME } |
                Select-Object -First 1

            if ($registeredEnvironment) {
                if ($registeredEnvironment.AzureADEndpoint.TrimEnd("/") -ne $LOGIN_ENDPOINT -or
                    $registeredEnvironment.GraphEndpoint.TrimEnd("/") -ne $GRAPH_ENDPOINT) {
                    throw "Registered Graph environment '$GRAPH_ENVIRONMENT_NAME' does not match the supplied custom endpoints."
                }
            } else {
                Add-MgEnvironment -Name $GRAPH_ENVIRONMENT_NAME `
                    -AzureADEndpoint $LOGIN_ENDPOINT `
                    -GraphEndpoint $GRAPH_ENDPOINT `
                    -ErrorAction Stop | Out-Null
            }
        }

        # --- Connect to Graph ------------------------------------------------
        if ($AZURE_AUTH_MODE -eq "ManagedIdentity") {
            Write-LogMessage "Connecting to Microsoft Graph using managed identity..."
            if ([string]::IsNullOrEmpty($AZURE_MANAGED_IDENTITY_CLIENT_ID)) {
                Connect-MgGraph -Identity -Environment $GRAPH_ENVIRONMENT_NAME -NoWelcome -ErrorAction Stop
            } else {
                Connect-MgGraph -Identity -ClientId $AZURE_MANAGED_IDENTITY_CLIENT_ID -Environment $GRAPH_ENVIRONMENT_NAME -NoWelcome -ErrorAction Stop
            }
        } elseif ($AZURE_AUTH_MODE -eq "Certificate") {
            Write-LogMessage "Connecting to Microsoft Graph using certificate authentication (Tenant: $AZURE_TENANT_ID)..."
            Connect-MgGraph -ClientId $AZURE_CONNECTION_APPID -TenantId $AZURE_TENANT_ID -CertificateThumbprint $AZURE_CERT_THUMBPRINT -Environment $GRAPH_ENVIRONMENT_NAME -NoWelcome -ErrorAction Stop
        } else {
            Write-LogMessage "Connecting to Microsoft Graph (Tenant: $AZURE_TENANT_ID)..."
            Connect-MgGraph -TenantId $AZURE_TENANT_ID -ClientSecretCredential $ClientSecretCredential -Environment $GRAPH_ENVIRONMENT_NAME -NoWelcome -ErrorAction Stop
        }
        Write-LogMessage "Connected to Microsoft Graph successfully"

        # --- Upload the certificate ------------------------------------------
        # onPremisesPublishing is beta-only; Update-MgApplication targets v1.0 and rejects it.
        Write-LogMessage "Uploading certificate to Application Proxy..."
        $updateUri = "$GRAPH_ENDPOINT/beta/applications/$APP_PROXY_OBJECT_ID"
        Invoke-MgGraphRequest -Method PATCH -Uri $updateUri -Body ($params | ConvertTo-Json -Depth 10) -ContentType "application/json" -ErrorAction Stop
        Write-LogMessage "Certificate uploaded to Azure App Proxy successfully!"

        # --- Verify the upload -----------------------------------------------
        Write-LogMessage "=========================================="
        Write-LogMessage "Verifying certificate upload..."
        Write-LogMessage "=========================================="

        # $APP_PROXY_OBJECT_ID is the application object ID; query onPremisesPublishing directly.
        $certMetadata = Invoke-MgGraphRequest -Method GET -Uri $verifyUri -ErrorAction Stop

        if ($certMetadata) {
            $meta = $certMetadata.verifiedCustomDomainCertificatesMetadata

            Write-LogMessage "Certificate verified on Azure App Proxy:"
            Write-LogMessage "  External URL   : $($certMetadata.externalUrl)"
            Write-LogMessage "  Subject        : $($meta.subjectName)"
            Write-LogMessage "  Thumbprint     : $($meta.thumbprint)"
            Write-LogMessage "  Issue Date     : $($meta.issueDate)"
            Write-LogMessage "  Expiry Date    : $($meta.expiryDate)"
            Write-LogMessage "  Serial Number  : $CERT_SERIAL"

            # Thumbprint match check (compare case-insensitively; Graph may omit separators)
            if ($meta.thumbprint) {
                $reported = ($meta.thumbprint -replace '[^0-9A-Fa-f]', '')
                $expected = ($CERT_THUMBPRINT -replace '[^0-9A-Fa-f]', '')
                if ($reported -ieq $expected) {
                    Write-LogMessage "SUCCESS: Thumbprint verification passed - certificate matches!"
                } else {
                    Write-LogMessage "WARNING: Thumbprint mismatch!"
                    Write-LogMessage "  Expected : $expected"
                    Write-LogMessage "  Found    : $reported"
                }
            }

            # Days until expiry
            if ($meta.expiryDate) {
                try {
                    $expiryDate      = [DateTime]::Parse($meta.expiryDate)
                    $daysUntilExpiry = ($expiryDate - (Get-Date)).Days
                    Write-LogMessage "  Days until expiry: $daysUntilExpiry"
                } catch {
                    Write-LogMessage "WARNING: Could not parse expiry date '$($meta.expiryDate)': $_"
                }
            }
        } else {
            Write-LogMessage "WARNING: Could not retrieve certificate metadata for verification"
        }

        # --- Clean session teardown ------------------------------------------
        Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null
        Write-LogMessage "Disconnected from Microsoft Graph"
    }
} catch {
    Write-LogMessage "ERROR: Azure App Proxy upload failed: $_"
    Write-LogMessage "Error details: $($_.Exception.Message)"
    # Best-effort disconnect before exiting (no-op in dry run / if never connected)
    try { Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null } catch { }
    exit 1
} finally {
    # Clear the secret and the in-memory PFX bytes as soon as we are done
    if ($secureSecret) { $secureSecret.Dispose() }
    if ($pfxBytes)     { [Array]::Clear($pfxBytes, 0, $pfxBytes.Length) }
}

# ============================================================================
# END OF CUSTOM SCRIPT SECTION
# ============================================================================

Write-LogMessage "=========================================="
Write-LogMessage "Script execution completed successfully"
Write-LogMessage "=========================================="

exit 0