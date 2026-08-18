# ============================================================
# DNS SPEED TEST
# ============================================================
#
# Tests a known-good list of domains against two DNS servers.
#
# The domain list is read from:
#
#     known-good-domains.txt
#
# Each domain is tested against BOTH DNS servers.
#
# Results:
#   - Individual response time
#   - Success / failure
#   - Average
#   - Trimmed average (slowest 1% removed)
#   - Median
#   - P95
#   - P99
#   - Minimum
#   - Maximum
#   - Standard deviation
#   - Per-domain comparison
#
# ============================================================


# ============================================================
# CONFIGURATION
# ============================================================

param(
    [string]$DnsServer1 = "10.0.25.120",
    [string]$DnsServer2 = "10.0.25.2",

    [string]$DomainFile = ".\known-good-domains.txt",

    [int]$Concurrency = 50
)

# ============================================================
# PRE-FLIGHT DNS CHECK
# ============================================================

Write-Host ""
Write-Host "============================================================"
Write-Host " DNS SERVER PRE-FLIGHT CHECK"
Write-Host "============================================================"
Write-Host ""

Write-Host "Server 1: $DnsServer1"
Write-Host "Server 2: $DnsServer2"
Write-Host ""

# Use several well-known domains for the health check.
$HealthCheckDomains = @(
    "google.com",
    "cloudflare.com",
    "microsoft.com"
)


function Test-DnsServerHealth {

    param(
        [string]$Server
    )

    Write-Host "Testing $Server..." -ForegroundColor Cyan

    $Passed = 0
    $Times = @()

    foreach ($Domain in $HealthCheckDomains) {

        $Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

        try {

            Resolve-DnsName `
                -Name $Domain `
                -Server $Server `
                -Type A `
                -DnsOnly `
                -ErrorAction Stop |
                Out-Null

            $Stopwatch.Stop()

            $Time = [Math]::Round(
                $Stopwatch.Elapsed.TotalMilliseconds,
                3
            )

            $Times += $Time
            $Passed++

            Write-Host "  $Domain : $Time ms" `
                -ForegroundColor Green

        }
        catch {

            $Stopwatch.Stop()

            Write-Host "  $Domain : FAILED" `
                -ForegroundColor Red

            Write-Host "    $($_.Exception.Message)" `
                -ForegroundColor DarkYellow
        }
    }

    Write-Host ""

    if ($Passed -eq $HealthCheckDomains.Count) {

        $Average = (
            $Times |
                Measure-Object -Average
        ).Average

        Write-Host "$Server : HEALTHY" `
            -ForegroundColor Green

        Write-Host "Average response: $(
            "{0:N3}" -f $Average
        ) ms"

        Write-Host ""

        return $true
    }

    Write-Host "$Server : FAILED HEALTH CHECK" `
        -ForegroundColor Red

    Write-Host ""

    return $false
}


# ============================================================
# CHECK BOTH SERVERS
# ============================================================

$Server1Healthy = Test-DnsServerHealth `
    -Server $DnsServer1


$Server2Healthy = Test-DnsServerHealth `
    -Server $DnsServer2


# ============================================================
# ABORT IF EITHER SERVER FAILED
# ============================================================

if (
    -not $Server1Healthy -or
    -not $Server2Healthy
) {

    Write-Host ""
    Write-Host "============================================================"
    Write-Host " BENCHMARK ABORTED"
    Write-Host "============================================================"
    Write-Host ""

    if (-not $Server1Healthy) {

        Write-Host "$DnsServer1 failed the DNS health check." `
            -ForegroundColor Red
    }

    if (-not $Server2Healthy) {

        Write-Host "$DnsServer2 failed the DNS health check." `
            -ForegroundColor Red
    }

    Write-Host ""
    Write-Host "Both DNS servers must be responding before"
    Write-Host "the performance benchmark can start."
    Write-Host ""

    exit 1
}


Write-Host "Both DNS servers passed the health check." `
    -ForegroundColor Green

Write-Host ""
Write-Host "Starting benchmark..."
Write-Host ""

# ============================================================
# CHECK DOMAIN FILE
# ============================================================

if (-not (Test-Path $DomainFile)) {

    Write-Host ""
    Write-Host "ERROR: Domain list not found:" -ForegroundColor Red
    Write-Host $DomainFile
    Write-Host ""
    Write-Host "Create a file called known-good-domains.txt"
    Write-Host "containing one known-good domain per line."
    Write-Host ""

    exit 1
}


# ============================================================
# LOAD DOMAINS
# ============================================================

$Domains = @(
    Get-Content $DomainFile |
        ForEach-Object {
            $_.Trim().ToLower()
        } |
        Where-Object {
            $_ -and
            $_ -notmatch "^#"
        } |
        Sort-Object -Unique
)


if ($Domains.Count -eq 0) {

    Write-Host ""
    Write-Host "ERROR: No domains found in $DomainFile" `
        -ForegroundColor Red
    Write-Host ""

    exit 1
}


# ============================================================
# RANDOMISE DOMAIN ORDER
# ============================================================

$Random = [System.Random]::new()

$Domains = @(
    $Domains |
        Sort-Object {
            $Random.Next()
        }
)


# ============================================================
# OUTPUT DIRECTORY
# ============================================================

$Timestamp = Get-Date -Format "yyyyMMdd-HHmmss"

$OutputDirectory = Join-Path `
    $PWD `
    "dns-benchmark-$Timestamp"

New-Item `
    -ItemType Directory `
    -Path $OutputDirectory `
    -Force |
    Out-Null


# ============================================================
# HEADER
# ============================================================

Write-Host ""
Write-Host "============================================================"
Write-Host " DNS PERFORMANCE TEST"
Write-Host "============================================================"
Write-Host ""

Write-Host "DNS Server 1 : $DnsServer1"
Write-Host "DNS Server 2 : $DnsServer2"
Write-Host "Domains      : $($Domains.Count)"
Write-Host "Concurrency  : $Concurrency"
Write-Host ""

Write-Host "Testing known-good domains only." -ForegroundColor Cyan
Write-Host ""


# ============================================================
# TEST FUNCTION
# ============================================================

function Test-DnsServer {

    param(
        [string]$Server,
        [string]$Domain
    )

    $Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    try {

        Resolve-DnsName `
            -Name $Domain `
            -Server $Server `
            -Type A `
            -DnsOnly `
            -ErrorAction Stop |
            Out-Null

        $Stopwatch.Stop()

        return [PSCustomObject]@{
            Server       = $Server
            Domain       = $Domain
            Success      = $true
            ResponseTime = [Math]::Round(
                $Stopwatch.Elapsed.TotalMilliseconds,
                3
            )
            Error        = ""
        }

    }
    catch {

        $Stopwatch.Stop()

        return [PSCustomObject]@{
            Server       = $Server
            Domain       = $Domain
            Success      = $false
            ResponseTime = $null
            Error        = $_.Exception.Message
        }
    }
}


# ============================================================
# RUNSPACE POOL
# ============================================================

$RunspacePool = [RunspaceFactory]::CreateRunspacePool(
    1,
    $Concurrency
)

$RunspacePool.Open()


# ============================================================
# CREATE JOBS
# ============================================================

$Jobs = @()

$StartTime = Get-Date


foreach ($Domain in $Domains) {

    $PowerShell = [PowerShell]::Create()

    $PowerShell.RunspacePool = $RunspacePool

    [void]$PowerShell.AddScript({

        param(
            $Domain,
            $Server1,
            $Server2
        )

        function Invoke-Test {

            param(
                [string]$Server,
                [string]$Domain
            )

            $Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

            try {

                Resolve-DnsName `
                    -Name $Domain `
                    -Server $Server `
                    -Type A `
                    -DnsOnly `
                    -ErrorAction Stop |
                    Out-Null

                $Stopwatch.Stop()

                [PSCustomObject]@{
                    Server       = $Server
                    Domain       = $Domain
                    Success      = $true
                    ResponseTime = [Math]::Round(
                        $Stopwatch.Elapsed.TotalMilliseconds,
                        3
                    )
                    Error        = ""
                }

            }
            catch {

                $Stopwatch.Stop()

                [PSCustomObject]@{
                    Server       = $Server
                    Domain       = $Domain
                    Success      = $false
                    ResponseTime = $null
                    Error        = $_.Exception.Message
                }
            }
        }

        Invoke-Test -Server $Server1 -Domain $Domain
        Invoke-Test -Server $Server2 -Domain $Domain

    }).AddArgument($Domain).
       AddArgument($DnsServer1).
       AddArgument($DnsServer2)


    $Async = $PowerShell.BeginInvoke()


    $Jobs += [PSCustomObject]@{
        Domain     = $Domain
        PowerShell = $PowerShell
        Async      = $Async
    }
}


# ============================================================
# COLLECT RESULTS
# ============================================================

$Results = New-Object `
    System.Collections.Generic.List[object]


$Completed = 0
$Total = $Jobs.Count


while ($Completed -lt $Total) {

    foreach ($Job in @($Jobs)) {

        if (
            $null -ne $Job.Async -and
            $Job.Async.IsCompleted
        ) {

            try {

                $Output = $Job.PowerShell.EndInvoke(
                    $Job.Async
                )

                foreach ($Result in $Output) {

                    if ($null -ne $Result.Server) {

                        $Results.Add($Result)
                    }
                }

            }
            catch {

                Write-Host ""
                Write-Host "Job failed for $($Job.Domain):" `
                    -ForegroundColor Yellow
                Write-Host $_.Exception.Message
            }


            $Job.PowerShell.Dispose()

            $Job.Async = $null

            $Completed++
        }
    }


    $Percent = (
        $Completed /
        $Total
    ) * 100


    Write-Progress `
        -Activity "Testing DNS servers" `
        -Status "$Completed / $Total domains" `
        -PercentComplete $Percent


    Start-Sleep -Milliseconds 10
}


Write-Progress `
    -Activity "Testing DNS servers" `
    -Completed


$EndTime = Get-Date

$Duration = $EndTime - $StartTime


# ============================================================
# CLOSE RUNSPACE
# ============================================================

$RunspacePool.Close()
$RunspacePool.Dispose()


# ============================================================
# SPLIT RESULTS
# ============================================================

$Server1Results = @(
    $Results |
        Where-Object {
            $_.Server -eq $DnsServer1
        }
)

$Server2Results = @(
    $Results |
        Where-Object {
            $_.Server -eq $DnsServer2
        }
)


# ============================================================
# STATISTICS FUNCTION
# ============================================================

function Get-Statistics {

    param(
        [array]$InputResults
    )


    $Successful = @(
        $InputResults |
            Where-Object {
                $_.Success -eq $true
            } |
            Sort-Object ResponseTime
    )


    if ($Successful.Count -eq 0) {

        return [PSCustomObject]@{
            Queries          = $InputResults.Count
            Successful       = 0
            Failed           = $InputResults.Count
            AverageMs        = 0
            TrimmedAverageMs = 0
            MedianMs         = 0
            P95Ms            = 0
            P99Ms            = 0
            MinMs            = 0
            MaxMs            = 0
            StdDevMs         = 0
        }
    }


    $Times = @(
        $Successful |
            ForEach-Object {
                [double]$_.ResponseTime
            }
    )


    $Count = $Times.Count


    # --------------------------------------------------------
    # Average
    # --------------------------------------------------------

    $Average = (
        $Times |
            Measure-Object -Average
    ).Average


    # --------------------------------------------------------
    # Median
    # --------------------------------------------------------

    if (($Count % 2) -eq 0) {

        $Median = (
            $Times[
                ($Count / 2) - 1
            ] +
            $Times[
                ($Count / 2)
            ]
        ) / 2

    }
    else {

        $Median = $Times[
            [Math]::Floor($Count / 2)
        ]
    }


    # --------------------------------------------------------
    # Percentiles
    # --------------------------------------------------------

    $P95Index = [Math]::Ceiling(
        $Count * 0.95
    ) - 1


    $P99Index = [Math]::Ceiling(
        $Count * 0.99
    ) - 1


    $P95 = $Times[
        [Math]::Max(0, $P95Index)
    ]


    $P99 = $Times[
        [Math]::Max(0, $P99Index)
    ]


    # --------------------------------------------------------
    # Trimmed average
    #
    # Remove the slowest 1%.
    # --------------------------------------------------------

    $RemoveCount = [Math]::Floor(
        $Count * 0.01
    )


    if ($RemoveCount -lt 1) {
        $RemoveCount = 1
    }


    $TrimmedCount = $Count - $RemoveCount


    if ($TrimmedCount -gt 0) {

        $TrimmedTimes = $Times[
            0..($TrimmedCount - 1)
        ]


        $TrimmedAverage = (
            $TrimmedTimes |
                Measure-Object -Average
        ).Average

    }
    else {

        $TrimmedAverage = $Average
    }


    # --------------------------------------------------------
    # Standard deviation
    # --------------------------------------------------------

    $Variance = (
        $Times |
            ForEach-Object {
                ($_ - $Average) * ($_ - $Average)
            } |
            Measure-Object -Average
    ).Average


    $StdDev = [Math]::Sqrt($Variance)


    # --------------------------------------------------------
    # Return
    # --------------------------------------------------------

    return [PSCustomObject]@{

        Queries = $InputResults.Count

        Successful = $Successful.Count

        Failed = (
            $InputResults.Count -
            $Successful.Count
        )

        AverageMs = [Math]::Round(
            $Average,
            3
        )

        TrimmedAverageMs = [Math]::Round(
            $TrimmedAverage,
            3
        )

        MedianMs = [Math]::Round(
            $Median,
            3
        )

        P95Ms = [Math]::Round(
            $P95,
            3
        )

        P99Ms = [Math]::Round(
            $P99,
            3
        )

        MinMs = [Math]::Round(
            $Times[0],
            3
        )

        MaxMs = [Math]::Round(
            $Times[-1],
            3
        )

        StdDevMs = [Math]::Round(
            $StdDev,
            3
        )
    }
}


# ============================================================
# CALCULATE STATISTICS
# ============================================================

$Stats1 = Get-Statistics `
    -InputResults $Server1Results


$Stats2 = Get-Statistics `
    -InputResults $Server2Results


# ============================================================
# PER-DOMAIN COMPARISON
# ============================================================

$ComparisonResults = @()


foreach ($Domain in $Domains) {

    $Result1 = $Server1Results |
        Where-Object {
            $_.Domain -eq $Domain
        } |
        Select-Object -First 1


    $Result2 = $Server2Results |
        Where-Object {
            $_.Domain -eq $Domain
        } |
        Select-Object -First 1


    if (
        $null -ne $Result1 -and
        $null -ne $Result2
    ) {

        $Difference = $null
        $Faster = "N/A"


        if (
            $Result1.Success -and
            $Result2.Success
        ) {

            $Difference =
                $Result2.ResponseTime -
                $Result1.ResponseTime


            if ($Difference -gt 0) {
                $Faster = $DnsServer1
            }
            elseif ($Difference -lt 0) {
                $Faster = $DnsServer2
            }
            else {
                $Faster = "Equal"
            }
        }


        $ComparisonResults += [PSCustomObject]@{

            Domain = $Domain

            "$DnsServer1 (ms)" =
                $Result1.ResponseTime

            "$DnsServer2 (ms)" =
                $Result2.ResponseTime

            DifferenceMs =
                $Difference

            Faster =
                $Faster

            Server1Success =
                $Result1.Success

            Server2Success =
                $Result2.Success
        }
    }
}


# ============================================================
# EXPORT RESULTS
# ============================================================

$Results |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "all-results.csv") `
        -NoTypeInformation


$Server1Results |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "server1-results.csv") `
        -NoTypeInformation


$Server2Results |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "server2-results.csv") `
        -NoTypeInformation


$ComparisonResults |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "domain-comparison.csv") `
        -NoTypeInformation


# ============================================================
# DISPLAY RESULTS
# ============================================================

Write-Host ""
Write-Host ""
Write-Host "============================================================"
Write-Host " RESULTS"
Write-Host "============================================================"
Write-Host ""


$Table = @(
    [PSCustomObject]@{
        Metric = "Queries"
        $DnsServer1 = $Stats1.Queries
        $DnsServer2 = $Stats2.Queries
    }

    [PSCustomObject]@{
        Metric = "Successful"
        $DnsServer1 = $Stats1.Successful
        $DnsServer2 = $Stats2.Successful
    }

    [PSCustomObject]@{
        Metric = "Failed"
        $DnsServer1 = $Stats1.Failed
        $DnsServer2 = $Stats2.Failed
    }

    [PSCustomObject]@{
        Metric = "Average"
        $DnsServer1 = "$($Stats1.AverageMs) ms"
        $DnsServer2 = "$($Stats2.AverageMs) ms"
    }

    [PSCustomObject]@{
        Metric = "Trimmed Average"
        $DnsServer1 = "$($Stats1.TrimmedAverageMs) ms"
        $DnsServer2 = "$($Stats2.TrimmedAverageMs) ms"
    }

    [PSCustomObject]@{
        Metric = "Median"
        $DnsServer1 = "$($Stats1.MedianMs) ms"
        $DnsServer2 = "$($Stats2.MedianMs) ms"
    }

    [PSCustomObject]@{
        Metric = "P95"
        $DnsServer1 = "$($Stats1.P95Ms) ms"
        $DnsServer2 = "$($Stats2.P95Ms) ms"
    }

    [PSCustomObject]@{
        Metric = "P99"
        $DnsServer1 = "$($Stats1.P99Ms) ms"
        $DnsServer2 = "$($Stats2.P99Ms) ms"
    }

    [PSCustomObject]@{
        Metric = "Minimum"
        $DnsServer1 = "$($Stats1.MinMs) ms"
        $DnsServer2 = "$($Stats2.MinMs) ms"
    }

    [PSCustomObject]@{
        Metric = "Maximum"
        $DnsServer1 = "$($Stats1.MaxMs) ms"
        $DnsServer2 = "$($Stats2.MaxMs) ms"
    }

    [PSCustomObject]@{
        Metric = "Std Dev"
        $DnsServer1 = "$($Stats1.StdDevMs) ms"
        $DnsServer2 = "$($Stats2.StdDevMs) ms"
    }
)


$Table |
    Format-Table -AutoSize


# ============================================================
# WINNER
# ============================================================

Write-Host ""
Write-Host "============================================================"
Write-Host " WINNER"
Write-Host "============================================================"
Write-Host ""


if (
    $Stats1.Successful -eq 0 -or
    $Stats2.Successful -eq 0
) {

    Write-Host "NO WINNER" -ForegroundColor Red
    Write-Host ""

    if ($Stats1.Successful -eq 0) {
        Write-Host "$DnsServer1 produced zero successful DNS queries." `
            -ForegroundColor Red
    }

    if ($Stats2.Successful -eq 0) {
        Write-Host "$DnsServer2 produced zero successful DNS queries." `
            -ForegroundColor Red
    }

    Write-Host ""
    Write-Host "The benchmark results cannot be compared."
}
elseif ($Stats1.TrimmedAverageMs -lt $Stats2.TrimmedAverageMs) {

    $Difference =
        $Stats2.TrimmedAverageMs -
        $Stats1.TrimmedAverageMs

    $Percentage =
        ($Difference / $Stats2.TrimmedAverageMs) * 100

    Write-Host "$DnsServer1 is faster." `
        -ForegroundColor Green

    Write-Host ""
    Write-Host "Trimmed average:"
    Write-Host "  $DnsServer1 : $(
        "{0:N3}" -f $Stats1.TrimmedAverageMs
    ) ms"

    Write-Host "  $DnsServer2 : $(
        "{0:N3}" -f $Stats2.TrimmedAverageMs
    ) ms"

    Write-Host ""
    Write-Host "Difference: $(
        "{0:N3}" -f $Difference
    ) ms"

    Write-Host "Faster by: $(
        "{0:N1}" -f $Percentage
    )%"
}
elseif ($Stats2.TrimmedAverageMs -lt $Stats1.TrimmedAverageMs) {

    $Difference =
        $Stats1.TrimmedAverageMs -
        $Stats2.TrimmedAverageMs

    $Percentage =
        ($Difference / $Stats1.TrimmedAverageMs) * 100

    Write-Host "$DnsServer2 is faster." `
        -ForegroundColor Green

    Write-Host ""
    Write-Host "Trimmed average:"
    Write-Host "  $DnsServer1 : $(
        "{0:N3}" -f $Stats1.TrimmedAverageMs
    ) ms"

    Write-Host "  $DnsServer2 : $(
        "{0:N3}" -f $Stats2.TrimmedAverageMs
    ) ms"

    Write-Host ""
    Write-Host "Difference: $(
        "{0:N3}" -f $Difference
    ) ms"

    Write-Host "Faster by: $(
        "{0:N1}" -f $Percentage
    )%"
}
else {

    Write-Host "The DNS servers have the same trimmed average." `
        -ForegroundColor Yellow
}

# ============================================================
# TEST INFORMATION
# ============================================================

Write-Host ""
Write-Host "============================================================"
Write-Host " TEST INFORMATION"
Write-Host "============================================================"
Write-Host ""

Write-Host "Domains tested : $($Domains.Count)"

Write-Host "Total queries  : $($Results.Count)"

Write-Host "Concurrency    : $Concurrency"

Write-Host "Test duration  : $(
    "{0:N3}" -f $Duration.TotalSeconds
) seconds"

Write-Host ""

Write-Host "Results saved to:"
Write-Host $OutputDirectory

Write-Host ""

Write-Host "Files:"
Write-Host "  all-results.csv"
Write-Host "  server1-results.csv"
Write-Host "  server2-results.csv"
Write-Host "  domain-comparison.csv"

Write-Host ""
Write-Host "============================================================"
Write-Host " COMPLETE"
Write-Host "============================================================"
Write-Host ""