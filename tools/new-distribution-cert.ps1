# Creates the fixed Apple Distribution certificate for the TestFlight workflows, on Windows, with nothing to install.
#
# Run it in PowerShell:
#   powershell -ExecutionPolicy Bypass -File .\new-distribution-cert.ps1
#
# 1. It makes a private key (kept in memory only) and a certificate request, Starlight.certSigningRequest, on your Desktop.
# 2. You upload that request in the Apple Developer portal as an Apple Distribution certificate and download distribution.cer.
# 3. It joins the certificate and the key into Starlight-Distribution.p12 (protected by a password you choose) on your Desktop
#    and copies the .p12 in base64 to the clipboard, ready for the DIST_CERT_P12 secret on GitHub.
#
# The private key is never written to disk unprotected and never leaves this PC except inside the password-protected .p12.

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Security

$desktop = [Environment]::GetFolderPath('Desktop')
$csrPath = Join-Path $desktop 'Starlight.certSigningRequest'
$p12Path = Join-Path $desktop 'Starlight-Distribution.p12'

# Private key: RSA 2048, exportable so it can go into the .p12
$params = New-Object System.Security.Cryptography.CngKeyCreationParameters
$params.ExportPolicy = [System.Security.Cryptography.CngExportPolicies]::AllowPlaintextExport
$params.Parameters.Add((New-Object System.Security.Cryptography.CngProperty('Length', [BitConverter]::GetBytes(2048), [System.Security.Cryptography.CngPropertyOptions]::None)))
$cngKey = [System.Security.Cryptography.CngKey]::Create([System.Security.Cryptography.CngAlgorithm]::Rsa, $null, $params)
$rsa = New-Object System.Security.Cryptography.RSACng($cngKey)

# Certificate request (Apple replaces the name with yours)
$request = New-Object System.Security.Cryptography.X509Certificates.CertificateRequest(
    'CN=Starlight CI, C=PT', $rsa,
    [System.Security.Cryptography.HashAlgorithmName]::SHA256,
    [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
$der = $request.CreateSigningRequest()
$b64 = [Convert]::ToBase64String($der)
$lines = for ($i = 0; $i -lt $b64.Length; $i += 64) { $b64.Substring($i, [Math]::Min(64, $b64.Length - $i)) }
$pem = "-----BEGIN CERTIFICATE REQUEST-----`n" + ($lines -join "`n") + "`n-----END CERTIFICATE REQUEST-----`n"
[IO.File]::WriteAllText($csrPath, $pem)

Write-Host ''
Write-Host "Certificate request saved: $csrPath" -ForegroundColor Green
Write-Host ''
Write-Host 'Now, in your browser:'
Write-Host '  1. developer.apple.com > Account > Certificates, Identifiers & Profiles > Certificates > +'
Write-Host '  2. Choose "Apple Distribution", Continue, upload Starlight.certSigningRequest from your Desktop'
Write-Host '  3. Download the certificate (distribution.cer)'
Write-Host ''
Write-Host 'Keep this window open: the private key only exists here until the .p12 is made.' -ForegroundColor Yellow
Write-Host ''

$cerPath = $null
while (-not $cerPath) {
    $answer = Read-Host 'Path to the downloaded .cer (Enter for Downloads\distribution.cer)'
    if ([string]::IsNullOrWhiteSpace($answer)) {
        $answer = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads\distribution.cer'
    }
    $answer = $answer.Trim('"')
    if (Test-Path $answer) { $cerPath = $answer } else { Write-Host "Not found: $answer" -ForegroundColor Red }
}

$certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new((Resolve-Path $cerPath).Path)
Write-Host "Certificate: $($certificate.Subject)"
Write-Host "Valid until: $($certificate.NotAfter)"

$withKey = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::CopyWithPrivateKey($certificate, $rsa)

$password = $null
while (-not $password) {
    $first = Read-Host 'Choose a password for the .p12' -AsSecureString
    $second = Read-Host 'Type it again' -AsSecureString
    $a = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($first))
    $b = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($second))
    if ($a.Length -lt 8) { Write-Host 'Use at least 8 characters.' -ForegroundColor Red }
    elseif ($a -ne $b) { Write-Host "The passwords don't match." -ForegroundColor Red }
    else { $password = $a }
}

# Windows PowerShell exports with 3DES/SHA1, which the macOS keychain on GitHub's runners opens
$p12 = $withKey.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Pkcs12, $password)
[IO.File]::WriteAllBytes($p12Path, $p12)
[Convert]::ToBase64String($p12) | Set-Clipboard

Write-Host ''
Write-Host "Saved: $p12Path" -ForegroundColor Green
Write-Host 'The .p12 in base64 is on the clipboard.' -ForegroundColor Green
Write-Host ''
Write-Host 'On GitHub: repository > Settings > Secrets and variables > Actions > New repository secret'
Write-Host '  DIST_CERT_P12       paste (Ctrl+V)'
Write-Host '  DIST_CERT_PASSWORD  the password you just chose'
Write-Host ''
Write-Host 'Then keep the .p12 and its password in your password manager and delete the .p12 and the'
Write-Host '.certSigningRequest from the Desktop. The certificate expires in a year: run this again then.'
