
# add and test


#### #1: if service not exist, write at error message

```script
foreach ($SearchWord in $SearchTerms) {
    $Matches = @(
        $AllServices | Where-Object {
            $_.Name -ieq $SearchWord -or
            $_.DisplayName -ieq $SearchWord
        }
    )

    if ($Matches.Count -eq 0) {
        Write-Host "*$SearchWord* service not exist" -ForegroundColor Yellow
        Add-CollectionError -Section "services" -Message "Service not found: $SearchWord"
        continue
    }
```

-----


