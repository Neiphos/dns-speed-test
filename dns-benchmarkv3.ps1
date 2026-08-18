# ============================================================
# DNS BENCHMARK v3
# ============================================================
#
# Tests two DNS servers using a known-good domain list.
#
# TESTS
#   1. Sequential random-domain test
#   2. Concurrent random-domain test
#   3. Repeated-domain / cache test
#
# REPORTS
#   - Average
#   - Trimmed average
#   - Median / P50
#   - P75
#   - P90
#   - P95
#   - P99
#   - P99.9
#   - Minimum
#   - Maximum
#   - Standard deviation
#   - Response-time buckets
#   - Slowest individual queries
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

    [int]$Concurrency = 50,

    [int]$RepeatedQueries = 25
)


# ============================================================
# LOAD DOMAIN LIST
# ============================================================

if (-not (Test-Path $DomainFile)) {

    Write-Host ""
    Write-Host "ERROR: Domain list not found:" -ForegroundColor Red
    Write-Host $DomainFile
    Write-Host ""

    exit 1
}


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
    Write-Host "ERROR: Domain list is empty." -ForegroundColor Red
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
# SELECT CACHE TEST DOMAIN
# ============================================================

$CacheTestDomain = $Domains[0]


# ============================================================
# OUTPUT DIRECTORY
# ============================================================

$Timestamp = Get-Date -Format "yyyyMMdd-HHmmss"

$OutputDirectory = Join-Path `
    $PWD `
    "dns-benchmark-v3-$Timestamp"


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
Write-Host " DNS PERFORMANCE BENCHMARK v3"
Write-Host "============================================================"
Write-Host ""

Write-Host "DNS Server 1 : $DnsServer1"
Write-Host "DNS Server 2 : $DnsServer2"
Write-Host "Domains      : $($Domains.Count)"
Write-Host "Concurrency  : $Concurrency"
Write-Host "Cache domain : $CacheTestDomain"
Write-Host "Cache queries: $RepeatedQueries"
Write-Host ""

Write-Host "Domain list  : $DomainFile"
Write-Host ""


# ============================================================
# PRE-FLIGHT CHECK
# ============================================================

Write-Host "============================================================"
Write-Host " PRE-FLIGHT DNS CHECK"
Write-Host "============================================================"
Write-Host ""


$HealthDomains = @(
    "google.com",
    "cloudflare.com",
    "microsoft.com"
)


function Test-DnsHealth {

    param(
        [string]$Server
    )


    Write-Host "Testing $Server..." -ForegroundColor Cyan


    $Times = @()


    foreach ($Domain in $HealthDomains) {

        $Stopwatch =
            [System.Diagnostics.Stopwatch]::StartNew()


        try {

            Resolve-DnsName `
                -Name $Domain `
                -Server $Server `
                -Type A `
                -DnsOnly `
                -ErrorAction Stop |
                Out-Null


            $Stopwatch.Stop()


            $Time =
                [Math]::Round(
                    $Stopwatch.Elapsed.TotalMilliseconds,
                    3
                )


            $Times += $Time


            Write-Host "  $Domain : $Time ms" `
                -ForegroundColor Green
        }
        catch {

            $Stopwatch.Stop()


            Write-Host "  $Domain : FAILED" `
                -ForegroundColor Red
        }
    }


    Write-Host ""


    if ($Times.Count -eq $HealthDomains.Count) {

        $Average =
            ($Times |
                Measure-Object -Average).Average


        Write-Host "$Server : HEALTHY" `
            -ForegroundColor Green


        Write-Host "Average: $(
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


$Health1 =
    Test-DnsHealth -Server $DnsServer1


$Health2 =
    Test-DnsHealth -Server $DnsServer2


if (-not $Health1 -or -not $Health2) {

    Write-Host "============================================================"
    Write-Host " BENCHMARK ABORTED"
    Write-Host "============================================================"
    Write-Host ""

    if (-not $Health1) {

        Write-Host "$DnsServer1 failed the health check." `
            -ForegroundColor Red
    }

    if (-not $Health2) {

        Write-Host "$DnsServer2 failed the health check." `
            -ForegroundColor Red
    }

    Write-Host ""
    Write-Host "Both DNS servers must pass the pre-flight check."
    Write-Host ""

    exit 1
}


Write-Host "Both DNS servers passed the health check." `
    -ForegroundColor Green

Write-Host ""


# ============================================================
# SEQUENTIAL TEST
# ============================================================

Write-Host "============================================================"
Write-Host " TEST 1 - SEQUENTIAL LATENCY"
Write-Host "============================================================"
Write-Host ""

Write-Host "One DNS query at a time."
Write-Host ""


function Invoke-SequentialTest {

    param(
        [string]$Server,
        [array]$Domains
    )


    $Results =
        New-Object System.Collections.Generic.List[object]


    $Counter = 0


    foreach ($Domain in $Domains) {

        $Counter++


        $Stopwatch =
            [System.Diagnostics.Stopwatch]::StartNew()


        $Success = $false

        $ErrorMessage = ""


        try {

            Resolve-DnsName `
                -Name $Domain `
                -Server $Server `
                -Type A `
                -DnsOnly `
                -ErrorAction Stop |
                Out-Null


            $Success = $true
        }
        catch {

            $ErrorMessage =
                $_.Exception.Message
        }


        $Stopwatch.Stop()


        $ResponseTime = $null


        if ($Success) {

            $ResponseTime =
                [Math]::Round(
                    $Stopwatch.Elapsed.TotalMilliseconds,
                    3
                )
        }


        $Results.Add(
            [PSCustomObject]@{

                Test = "Sequential"

                Timestamp = Get-Date

                Server = $Server

                Domain = $Domain

                Success = $Success

                ResponseTimeMs = $ResponseTime

                Error = $ErrorMessage
            }
        )


        $Percent =
            ($Counter / $Domains.Count) * 100


        Write-Progress `
            -Activity "Sequential test - $Server" `
            -Status "$Counter / $($Domains.Count)" `
            -PercentComplete $Percent
    }


    Write-Progress `
        -Activity "Sequential test - $Server" `
        -Completed


    return $Results
}


$SequentialStart =
    Get-Date


$Sequential1 =
    @(Invoke-SequentialTest `
        -Server $DnsServer1 `
        -Domains $Domains)


$Sequential2 =
    @(Invoke-SequentialTest `
        -Server $DnsServer2 `
        -Domains $Domains)


$SequentialEnd =
    Get-Date


# ============================================================
# CONCURRENT TEST
# ============================================================

Write-Host ""
Write-Host "============================================================"
Write-Host " TEST 2 - CONCURRENT / LOAD"
Write-Host "============================================================"
Write-Host ""

Write-Host "$Concurrency simultaneous DNS requests."
Write-Host ""


function Invoke-ConcurrentTest {

    param(
        [string]$Server1,
        [string]$Server2,
        [array]$Domains,
        [int]$Concurrency
    )


    $RunspacePool =
        [RunspaceFactory]::CreateRunspacePool(
            1,
            $Concurrency
        )


    $RunspacePool.Open()


    $Jobs = @()


    foreach ($Domain in $Domains) {

        foreach ($Server in @(
            $Server1,
            $Server2
        )) {

            $PowerShell =
                [PowerShell]::Create()


            $PowerShell.RunspacePool =
                $RunspacePool


            [void]$PowerShell.AddScript({

                param(
                    $Server,
                    $Domain
                )


                $Timestamp = Get-Date


                $Stopwatch =
                    [System.Diagnostics.Stopwatch]::StartNew()


                $Success = $false

                $ErrorMessage = ""


                try {

                    Resolve-DnsName `
                        -Name $Domain `
                        -Server $Server `
                        -Type A `
                        -DnsOnly `
                        -ErrorAction Stop |
                        Out-Null


                    $Success = $true
                }
                catch {

                    $ErrorMessage =
                        $_.Exception.Message
                }


                $Stopwatch.Stop()


                $ResponseTime = $null


                if ($Success) {

                    $ResponseTime =
                        [Math]::Round(
                            $Stopwatch.Elapsed.TotalMilliseconds,
                            3
                        )
                }


                [PSCustomObject]@{

                    Test = "Concurrent"

                    Timestamp = $Timestamp

                    Server = $Server

                    Domain = $Domain

                    Success = $Success

                    ResponseTimeMs = $ResponseTime

                    Error = $ErrorMessage
                }

            }).AddArgument($Server).
                AddArgument($Domain)


            $Async =
                $PowerShell.BeginInvoke()


            $Jobs +=
                [PSCustomObject]@{

                    Domain = $Domain

                    Server = $Server

                    PowerShell = $PowerShell

                    Async = $Async
                }
        }
    }


    $Results =
        New-Object System.Collections.Generic.List[object]


    $Total =
        $Jobs.Count


    $Completed = 0


    while ($Completed -lt $Total) {

        foreach ($Job in @($Jobs)) {

            if (
                $null -ne $Job.Async -and
                $Job.Async.IsCompleted
            ) {

                try {

                    $Output =
                        $Job.PowerShell.EndInvoke(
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
                    Write-Host "Concurrent job failed:" `
                        -ForegroundColor Red

                    Write-Host $_.Exception.Message
                }


                $Job.PowerShell.Dispose()

                $Job.Async = $null

                $Completed++
            }
        }


        $Percent =
            ($Completed / $Total) * 100


        Write-Progress `
            -Activity "Concurrent DNS test" `
            -Status "$Completed / $Total queries" `
            -PercentComplete $Percent


        Start-Sleep -Milliseconds 10
    }


    Write-Progress `
        -Activity "Concurrent DNS test" `
        -Completed


    $RunspacePool.Close()

    $RunspacePool.Dispose()


    return $Results
}


$ConcurrentStart =
    Get-Date


$ConcurrentResults =
    @(Invoke-ConcurrentTest `
        -Server1 $DnsServer1 `
        -Server2 $DnsServer2 `
        -Domains $Domains `
        -Concurrency $Concurrency)


$ConcurrentEnd =
    Get-Date


# ============================================================
# CACHE TEST
# ============================================================

Write-Host ""
Write-Host "============================================================"
Write-Host " TEST 3 - REPEATED / CACHE BEHAVIOUR"
Write-Host "============================================================"
Write-Host ""

Write-Host "Domain: $CacheTestDomain"
Write-Host "Queries per server: $RepeatedQueries"
Write-Host ""

Write-Host "This test repeatedly queries the same domain."
Write-Host "It helps establish cached-resolution behaviour."
Write-Host ""


function Invoke-CacheTest {

    param(
        [string]$Server,
        [string]$Domain,
        [int]$Count
    )


    $Results =
        New-Object System.Collections.Generic.List[object]


    for ($i = 1; $i -le $Count; $i++) {

        $Stopwatch =
            [System.Diagnostics.Stopwatch]::StartNew()


        $Success = $false

        $ErrorMessage = ""


        try {

            Resolve-DnsName `
                -Name $Domain `
                -Server $Server `
                -Type A `
                -DnsOnly `
                -ErrorAction Stop |
                Out-Null


            $Success = $true
        }
        catch {

            $ErrorMessage =
                $_.Exception.Message
        }


        $Stopwatch.Stop()


        $ResponseTime = $null


        if ($Success) {

            $ResponseTime =
                [Math]::Round(
                    $Stopwatch.Elapsed.TotalMilliseconds,
                    3
                )
        }


        $Results.Add(
            [PSCustomObject]@{

                Test = "Cache"

                Timestamp = Get-Date

                Server = $Server

                Domain = $Domain

                QueryNumber = $i

                Success = $Success

                ResponseTimeMs = $ResponseTime

                Error = $ErrorMessage
            }
        )


        Write-Progress `
            -Activity "Cache test - $Server" `
            -Status "$i / $Count" `
            -PercentComplete (
                ($i / $Count) * 100
            )
    }


    Write-Progress `
        -Activity "Cache test - $Server" `
        -Completed


    return $Results
}


$CacheStart =
    Get-Date


$CacheResults1 =
    @(Invoke-CacheTest `
        -Server $DnsServer1 `
        -Domain $CacheTestDomain `
        -Count $RepeatedQueries)


$CacheResults2 =
    @(Invoke-CacheTest `
        -Server $DnsServer2 `
        -Domain $CacheTestDomain `
        -Count $RepeatedQueries)


$CacheEnd =
    Get-Date


# ============================================================
# STATISTICS
# ============================================================

function Get-DnsStatistics {

    param(
        [array]$Results
    )


    $Successful = @(
        $Results |
            Where-Object {

                $_.Success -eq $true -and
                $null -ne $_.ResponseTimeMs

            } |
            Sort-Object ResponseTimeMs
    )


    $Times = @(
        $Successful |
            ForEach-Object {
                [double]$_.ResponseTimeMs
            }
    )


    if ($Times.Count -eq 0) {

        return [PSCustomObject]@{

            Queries = $Results.Count

            Successful = 0

            Failed = $Results.Count

            AverageMs = $null

            TrimmedAverageMs = $null

            P50Ms = $null

            P75Ms = $null

            P90Ms = $null

            P95Ms = $null

            P99Ms = $null

            P999Ms = $null

            MinMs = $null

            MaxMs = $null

            StdDevMs = $null
        }
    }


    $Count =
        $Times.Count


    $Average =
        ($Times |
            Measure-Object -Average).Average


    function Get-Percentile {

        param(
            [array]$Values,
            [double]$Percentile
        )


        $Index =
            [Math]::Ceiling(
                $Values.Count * $Percentile
            ) - 1


        $Index =
            [Math]::Max(
                0,
                [Math]::Min(
                    $Index,
                    $Values.Count - 1
                )
            )


        return $Values[$Index]
    }


    # --------------------------------------------------------
    # Trim slowest 1%
    # --------------------------------------------------------

    $RemoveCount =
        [Math]::Floor(
            $Count * 0.01
        )


    if ($RemoveCount -lt 1) {
        $RemoveCount = 1
    }


    $KeepCount =
        $Count - $RemoveCount


    if ($KeepCount -gt 0) {

        $Trimmed =
            $Times[
                0..($KeepCount - 1)
            ]


        $TrimmedAverage =
            ($Trimmed |
                Measure-Object -Average).Average
    }
    else {

        $TrimmedAverage =
            $Average
    }


    # --------------------------------------------------------
    # Standard deviation
    # --------------------------------------------------------

    $Variance =
        ($Times |
            ForEach-Object {

                ($_ - $Average) *
                ($_ - $Average)

            } |
            Measure-Object -Average).Average


    $StdDev =
        [Math]::Sqrt($Variance)


    return [PSCustomObject]@{

        Queries =
            $Results.Count

        Successful =
            $Successful.Count

        Failed =
            $Results.Count -
            $Successful.Count

        AverageMs =
            [Math]::Round(
                $Average,
                3
            )

        TrimmedAverageMs =
            [Math]::Round(
                $TrimmedAverage,
                3
            )

        P50Ms =
            [Math]::Round(
                (Get-Percentile $Times 0.50),
                3
            )

        P75Ms =
            [Math]::Round(
                (Get-Percentile $Times 0.75),
                3
            )

        P90Ms =
            [Math]::Round(
                (Get-Percentile $Times 0.90),
                3
            )

        P95Ms =
            [Math]::Round(
                (Get-Percentile $Times 0.95),
                3
            )

        P99Ms =
            [Math]::Round(
                (Get-Percentile $Times 0.99),
                3
            )

        P999Ms =
            [Math]::Round(
                (Get-Percentile $Times 0.999),
                3
            )

        MinMs =
            [Math]::Round(
                $Times[0],
                3
            )

        MaxMs =
            [Math]::Round(
                $Times[-1],
                3
            )

        StdDevMs =
            [Math]::Round(
                $StdDev,
                3
            )
    }
}


# ============================================================
# RESPONSE TIME BUCKETS
# ============================================================

function Get-DnsBuckets {

    param(
        [array]$Results
    )


    $Successful = @(
        $Results |
            Where-Object {

                $_.Success -eq $true -and
                $null -ne $_.ResponseTimeMs

            }
    )


    $Ranges = @(

        @{
            Name = "<10 ms"
            Min = 0
            Max = 10
        }

        @{
            Name = "10-50 ms"
            Min = 10
            Max = 50
        }

        @{
            Name = "50-100 ms"
            Min = 50
            Max = 100
        }

        @{
            Name = "100-500 ms"
            Min = 100
            Max = 500
        }

        @{
            Name = "500 ms-1 s"
            Min = 500
            Max = 1000
        }

        @{
            Name = "1-2 s"
            Min = 1000
            Max = 2000
        }

        @{
            Name = "2-3 s"
            Min = 2000
            Max = 3000
        }

        @{
            Name = "3-4 s"
            Min = 3000
            Max = 4000
        }

        @{
            Name = "4-5 s"
            Min = 4000
            Max = 5000
        }

        @{
            Name = ">5 s"
            Min = 5000
            Max = [double]::PositiveInfinity
        }
    )


    $Output = @()


    foreach ($Range in $Ranges) {

        $Count = @(
            $Successful |
                Where-Object {

                    $_.ResponseTimeMs -ge $Range.Min -and
                    $_.ResponseTimeMs -lt $Range.Max

                }
        ).Count


        $Percentage = 0


        if ($Successful.Count -gt 0) {

            $Percentage =
                [Math]::Round(
                    ($Count /
                    $Successful.Count) * 100,
                    2
                )
        }


        $Output +=
            [PSCustomObject]@{

                Range =
                    $Range.Name

                Count =
                    $Count

                Percentage =
                    $Percentage
            }
    }


    return $Output
}


# ============================================================
# SLOW QUERY REPORT
# ============================================================

function Get-SlowQueries {

    param(
        [array]$Results,
        [int]$Top = 20
    )


    return @(
        $Results |
            Where-Object {

                $_.Success -eq $true -and
                $null -ne $_.ResponseTimeMs

            } |
            Sort-Object ResponseTimeMs -Descending |
            Select-Object -First $Top
    )
}


# ============================================================
# CALCULATE STATISTICS
# ============================================================

$SeqStats1 =
    Get-DnsStatistics $Sequential1


$SeqStats2 =
    Get-DnsStatistics $Sequential2


$ConStats1 =
    Get-DnsStatistics (
        $ConcurrentResults |
            Where-Object {
                $_.Server -eq $DnsServer1
            }
    )


$ConStats2 =
    Get-DnsStatistics (
        $ConcurrentResults |
            Where-Object {
                $_.Server -eq $DnsServer2
            }
    )


$CacheStats1 =
    Get-DnsStatistics $CacheResults1


$CacheStats2 =
    Get-DnsStatistics $CacheResults2


# ============================================================
# SHOW STATISTICS
# ============================================================

function Show-Stats {

    param(
        [string]$Title,
        [object]$Stats1,
        [object]$Stats2
    )


    Write-Host ""
    Write-Host "============================================================"
    Write-Host " $Title"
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
            $DnsServer1 = $Stats1.AverageMs
            $DnsServer2 = $Stats2.AverageMs
        }

        [PSCustomObject]@{
            Metric = "Trimmed Average"
            $DnsServer1 = $Stats1.TrimmedAverageMs
            $DnsServer2 = $Stats2.TrimmedAverageMs
        }

        [PSCustomObject]@{
            Metric = "P50 / Median"
            $DnsServer1 = $Stats1.P50Ms
            $DnsServer2 = $Stats2.P50Ms
        }

        [PSCustomObject]@{
            Metric = "P75"
            $DnsServer1 = $Stats1.P75Ms
            $DnsServer2 = $Stats2.P75Ms
        }

        [PSCustomObject]@{
            Metric = "P90"
            $DnsServer1 = $Stats1.P90Ms
            $DnsServer2 = $Stats2.P90Ms
        }

        [PSCustomObject]@{
            Metric = "P95"
            $DnsServer1 = $Stats1.P95Ms
            $DnsServer2 = $Stats2.P95Ms
        }

        [PSCustomObject]@{
            Metric = "P99"
            $DnsServer1 = $Stats1.P99Ms
            $DnsServer2 = $Stats2.P99Ms
        }

        [PSCustomObject]@{
            Metric = "P99.9"
            $DnsServer1 = $Stats1.P999Ms
            $DnsServer2 = $Stats2.P999Ms
        }

        [PSCustomObject]@{
            Metric = "Minimum"
            $DnsServer1 = $Stats1.MinMs
            $DnsServer2 = $Stats2.MinMs
        }

        [PSCustomObject]@{
            Metric = "Maximum"
            $DnsServer1 = $Stats1.MaxMs
            $DnsServer2 = $Stats2.MaxMs
        }

        [PSCustomObject]@{
            Metric = "Std Dev"
            $DnsServer1 = $Stats1.StdDevMs
            $DnsServer2 = $Stats2.StdDevMs
        }
    )


    $Table |
        Format-Table -AutoSize
}


Show-Stats `
    -Title "SEQUENTIAL RESULTS" `
    -Stats1 $SeqStats1 `
    -Stats2 $SeqStats2


Show-Stats `
    -Title "CONCURRENT RESULTS" `
    -Stats1 $ConStats1 `
    -Stats2 $ConStats2


Show-Stats `
    -Title "CACHE / REPEATED DOMAIN RESULTS" `
    -Stats1 $CacheStats1 `
    -Stats2 $CacheStats2


# ============================================================
# SLOW QUERY REPORT
# ============================================================

Write-Host ""
Write-Host "============================================================"
Write-Host " SLOWEST SEQUENTIAL QUERIES"
Write-Host "============================================================"
Write-Host ""


$SlowSeq1 =
    Get-SlowQueries $Sequential1 20


$SlowSeq2 =
    Get-SlowQueries $Sequential2 20


Write-Host "DNS Server: $DnsServer1"
Write-Host ""


$SlowSeq1 |
    Select-Object Domain, ResponseTimeMs |
    Format-Table -AutoSize


Write-Host ""
Write-Host "DNS Server: $DnsServer2"
Write-Host ""


$SlowSeq2 |
    Select-Object Domain, ResponseTimeMs |
    Format-Table -AutoSize


Write-Host ""
Write-Host "============================================================"
Write-Host " SLOWEST CONCURRENT QUERIES"
Write-Host "============================================================"
Write-Host ""


$SlowCon1 =
    Get-SlowQueries (
        $ConcurrentResults |
            Where-Object {
                $_.Server -eq $DnsServer1
            }
    ) 20


$SlowCon2 =
    Get-SlowQueries (
        $ConcurrentResults |
            Where-Object {
                $_.Server -eq $DnsServer2
            }
    ) 20


Write-Host "DNS Server: $DnsServer1"
Write-Host ""


$SlowCon1 |
    Select-Object Domain, ResponseTimeMs |
    Format-Table -AutoSize


Write-Host ""
Write-Host "DNS Server: $DnsServer2"
Write-Host ""


$SlowCon2 |
    Select-Object Domain, ResponseTimeMs |
    Format-Table -AutoSize


# ============================================================
# RESPONSE DISTRIBUTION
# ============================================================

function Show-Buckets {

    param(
        [string]$Title,
        [array]$Buckets1,
        [array]$Buckets2
    )


    Write-Host ""
    Write-Host "============================================================"
    Write-Host " $Title"
    Write-Host "============================================================"
    Write-Host ""


    $Table = @()


    for (
        $i = 0;
        $i -lt $Buckets1.Count;
        $i++
    ) {

        $Table +=
            [PSCustomObject]@{

                Range =
                    $Buckets1[$i].Range

                "$DnsServer1 Count" =
                    $Buckets1[$i].Count

                "$DnsServer1 %" =
                    $Buckets1[$i].Percentage

                "$DnsServer2 Count" =
                    $Buckets2[$i].Count

                "$DnsServer2 %" =
                    $Buckets2[$i].Percentage
            }
    }


    $Table |
        Format-Table -AutoSize
}


$SeqBuckets1 =
    Get-DnsBuckets $Sequential1


$SeqBuckets2 =
    Get-DnsBuckets $Sequential2


$ConBuckets1 =
    Get-DnsBuckets (
        $ConcurrentResults |
            Where-Object {
                $_.Server -eq $DnsServer1
            }
    )


$ConBuckets2 =
    Get-DnsBuckets (
        $ConcurrentResults |
            Where-Object {
                $_.Server -eq $DnsServer2
            }
    )


Show-Buckets `
    -Title "SEQUENTIAL RESPONSE TIME DISTRIBUTION" `
    -Buckets1 $SeqBuckets1 `
    -Buckets2 $SeqBuckets2


Show-Buckets `
    -Title "CONCURRENT RESPONSE TIME DISTRIBUTION" `
    -Buckets1 $ConBuckets1 `
    -Buckets2 $ConBuckets2


# ============================================================
# CACHE QUERY-BY-QUERY OUTPUT
# ============================================================

Write-Host ""
Write-Host "============================================================"
Write-Host " CACHE TEST - INDIVIDUAL QUERIES"
Write-Host "============================================================"
Write-Host ""


$CacheTable = @()


for (
    $i = 0;
    $i -lt $RepeatedQueries;
    $i++
) {

    $CacheTable +=
        [PSCustomObject]@{

            Query =
                $($i + 1)

            "$DnsServer1 ms" =
                $CacheResults1[$i].ResponseTimeMs

            "$DnsServer2 ms" =
                $CacheResults2[$i].ResponseTimeMs
        }
}


$CacheTable |
    Format-Table -AutoSize


# ============================================================
# DOMAIN COMPARISON
# ============================================================

$Comparison = @()


foreach ($Domain in $Domains) {

    $A =
        $Sequential1 |
            Where-Object {
                $_.Domain -eq $Domain
            } |
            Select-Object -First 1


    $B =
        $Sequential2 |
            Where-Object {
                $_.Domain -eq $Domain
            } |
            Select-Object -First 1


    if (
        $null -ne $A -and
        $null -ne $B
    ) {

        $Difference = $null

        $Faster = "N/A"


        if (
            $A.Success -and
            $B.Success
        ) {

            $Difference =
                $A.ResponseTimeMs -
                $B.ResponseTimeMs


            if ($Difference -lt 0) {

                $Faster =
                    $DnsServer1
            }
            elseif ($Difference -gt 0) {

                $Faster =
                    $DnsServer2
            }
            else {

                $Faster = "Equal"
            }
        }


        $Comparison +=
            [PSCustomObject]@{

                Domain =
                    $Domain

                "$DnsServer1 (ms)" =
                    $A.ResponseTimeMs

                "$DnsServer2 (ms)" =
                    $B.ResponseTimeMs

                DifferenceMs =
                    $Difference

                Faster =
                    $Faster

                Server1Success =
                    $A.Success

                Server2Success =
                    $B.Success
            }
    }
}


# ============================================================
# EXPORT RESULTS
# ============================================================

$Sequential1 |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "sequential-server1.csv") `
        -NoTypeInformation


$Sequential2 |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "sequential-server2.csv") `
        -NoTypeInformation


$ConcurrentResults |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "concurrent-results.csv") `
        -NoTypeInformation


$CacheResults1 |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "cache-server1.csv") `
        -NoTypeInformation


$CacheResults2 |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "cache-server2.csv") `
        -NoTypeInformation


$Comparison |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "sequential-domain-comparison.csv") `
        -NoTypeInformation


$SeqBuckets1 |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "sequential-buckets-server1.csv") `
        -NoTypeInformation


$SeqBuckets2 |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "sequential-buckets-server2.csv") `
        -NoTypeInformation


$ConBuckets1 |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "concurrent-buckets-server1.csv") `
        -NoTypeInformation


$ConBuckets2 |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "concurrent-buckets-server2.csv") `
        -NoTypeInformation


$AllResults = @(
    $Sequential1
    $Sequential2
    $ConcurrentResults
    $CacheResults1
    $CacheResults2
)


$AllResults |
    Export-Csv `
        (Join-Path `
            $OutputDirectory `
            "all-results.csv") `
        -NoTypeInformation


# ============================================================
# TEST DURATIONS
# ============================================================

$SequentialDuration =
    $SequentialEnd -
    $SequentialStart


$ConcurrentDuration =
    $ConcurrentEnd -
    $ConcurrentStart


$CacheDuration =
    $CacheEnd -
    $CacheStart


# ============================================================
# FINAL INFORMATION
# ============================================================

Write-Host ""
Write-Host "============================================================"
Write-Host " TEST INFORMATION"
Write-Host "============================================================"
Write-Host ""

Write-Host "Domains tested       : $($Domains.Count)"
Write-Host "Concurrency          : $Concurrency"
Write-Host "Cache queries        : $RepeatedQueries"
Write-Host "Cache domain         : $CacheTestDomain"

Write-Host ""

Write-Host "Sequential duration  : $(
    "{0:N3}" -f
    $SequentialDuration.TotalSeconds
) seconds"

Write-Host "Concurrent duration  : $(
    "{0:N3}" -f
    $ConcurrentDuration.TotalSeconds
) seconds"

Write-Host "Cache test duration  : $(
    "{0:N3}" -f
    $CacheDuration.TotalSeconds
) seconds"

Write-Host ""

Write-Host "Results saved to:"
Write-Host $OutputDirectory

Write-Host ""

Write-Host "Files:"
Write-Host "  sequential-server1.csv"
Write-Host "  sequential-server2.csv"
Write-Host "  concurrent-results.csv"
Write-Host "  cache-server1.csv"
Write-Host "  cache-server2.csv"
Write-Host "  sequential-domain-comparison.csv"
Write-Host "  sequential-buckets-server1.csv"
Write-Host "  sequential-buckets-server2.csv"
Write-Host "  concurrent-buckets-server1.csv"
Write-Host "  concurrent-buckets-server2.csv"
Write-Host "  all-results.csv"

Write-Host ""
Write-Host "============================================================"
Write-Host " COMPLETE"
Write-Host "============================================================"
Write-Host ""