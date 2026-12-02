<a name="topage"></a>

# 02_shortcut

### Notes 
* PS1 (PowerShell) property shortcut config.
* create a shortcut and set this parameters. 
* make your program load correctly.


----

#### sample #1 shortcut property

##### Target (local drive)
```
C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\Scripts\AC.ps1"
```

##### Start in
```
C:\Windows\System32\WindowsPowerShell\v1.0
```

----

#### sample #2 shortcut property

##### Target (network)
```
C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -WindowStyle Hidden -ExecutionPolicy Bypass -File "\\path\AC.ps1"
```

##### Start in
```
C:\Windows\System32\WindowsPowerShell\v1.0
```

----

#### sample #3 shortcut property

##### Target (network)
```
C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -WindowStyle Hidden -ExecutionPolicy Bypass -File "\\path\AC.ps1"
```

##### Start in
```
C:\Windows\System32\WindowsPowerShell\v1.0
```


##### run as `administrator`

* Advanced Properties
    * [x] Run as administrator

----

<p align="right">(<a href="#topage">back to top</a>)</p>
<br/>
<br/>
