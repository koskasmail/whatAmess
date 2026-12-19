
# icn mobile

##### what this code do 

This is the **Gradle Wrapper startup batch script for Windows** (typically named `gradlew.bat`). Its job is to launch Gradle for your project using a specific, self-contained wrapper JAR (`gradle-wrapper.jar`) rather than relying on whatever version of Gradle happens to be installed globally on your machine.

### How It Works

* **Environment setup:** Turns off command echoing (unless `DEBUG` is set), isolates environment variable changes with `setlocal` on Windows NT, and determines the script's directory (`APP_HOME`) and base name (`APP_BASE_NAME`).


* **Java detection:** Checks `JAVA_HOME` first and points `JAVA_EXE` to `%JAVA_HOME%/bin/java.exe` (verifying it exists). If `JAVA_HOME` isn't set, it falls back to `java.exe` on `PATH` and prints an error if neither works.


* **Argument parsing:** Collects command-line arguments across Windows NT (`cmd.exe`), legacy Windows shells, and 4NT.


* **Gradle execution:** Sets `CLASSPATH` to `%APP_HOME%\gradle\wrapper\gradle-wrapper.jar` and runs `org.gradle.wrapper.GradleWrapperMain` with your JVM options (`DEFAULT_JVM_OPTS`, `JAVA_OPTS`, `GRADLE_OPTS`) and arguments.


* **Exit handling:** Cleans up `setlocal` on success, or exits with code `1` (or calls `exit` if `GRADLE_EXIT_CONSOLE` is set) on failure.



### Why You See It in Repos

Committed alongside `gradlew` (macOS/Linux) and `gradle/wrapper/`, it guarantees every developer and CI runner builds with the exact Gradle version configured for the project. Usually you don't need to edit it directly—if you're hitting Java errors when running `.\gradlew`, setting `JAVA_HOME` to a valid JDK path is the first fix.

------

##### is this a offline script ?

**Partially—the script itself runs locally, but the build it triggers is not guaranteed to be offline.**

### What Happens Offline vs. Online

* **The `.bat` file itself:** Runs 100% locally on your machine with no network code inside it.
* **Gradle wrapper download:** `org.gradle.wrapper.GradleWrapperMain` reads `gradle/wrapper/gradle-wrapper.properties` (`distributionUrl`). If that exact Gradle version is already cached on disk (typically under `%USERPROFILE%\.gradle\wrapper\dists`), it runs offline; otherwise it downloads Gradle over the network.
* **Project dependencies & plugins:** Building code can still require internet access to fetch libraries or plugins unless your caches and repositories are already populated locally.

### How to Force Offline Builds

* Pass `--offline` (for example, `.\gradlew.bat build --offline`) to stop Gradle from attempting network lookups.
* If you are setting up an air-gapped or CI environment, pre-populate the Gradle wrapper distribution and dependency cache (or point to an internal mirror) before running builds.

------

##### q

```
what should i do to get this script running offline, how can i know if i have all the dependencies available can i make a online version and that move it to offline environment with one touch ?
```

##### a

Yes—you can build a **one-touch offline bundle** on an internet-connected Windows machine and move it to an air-gapped machine, provided you warm up **both** the Gradle wrapper distribution and the project's dependency/plugin cache first.

### 1. How to Check If All Dependencies Are Available

Gradle does not have a single "list everything that might ever be needed" check, because tasks, build variants, and plugins can resolve different artifacts.

* **Dry-run / offline test:** Run `.\gradlew.bat <your-tasks> --offline --rerun-tasks` (for example, `build test assembleRelease`) on a machine with no network access—or temporarily disconnect Wi-Fi/Ethernet.
* **Verify the wrapper ZIP:** Check `gradle\wrapper\gradle-wrapper.properties` for `distributionUrl`, then confirm the matching ZIP and unpacked Gradle binary exist under `%USERPROFILE%\.gradle\wrapper\dists`.
* **Verify cached artifacts:** Check `%USERPROFILE%\.gradle\caches` for resolved libraries, plugins, and metadata. Watch out for dynamic versions (like `+` or `SNAPSHOT`), which can fail or behave differently offline.

### 2. Build the Offline Bundle & Move It in One Touch

Follow these steps in order to create a portable bundle on the online machine and unpack it on the offline machine:

1. **Warm Up All Needed Tasks Online:** Online machine.
Run every Gradle task you will need offline (including tests, lint, or flavor/variant builds) so Gradle downloads all plugins, wrapper distributions, and transitive dependencies into `%USERPROFILE%\.gradle`.
*Verification:* The command finishes with `BUILD SUCCESSFUL` without unresolved dependency errors.


2. **Package Project and Gradle Cache:** Online machine, one-touch script.
Run a single PowerShell/batch script that stops Gradle daemons (`.\gradlew.bat --stop`), copies your project folder, and archives `%USERPROFILE%\.gradle\wrapper\dists` plus the needed parts of `%USERPROFILE%\.gradle\caches` (excluding temporary lock/daemon files if present) into one `.zip` or `.tar` bundle.
*Verification:* The archive contains both the project source (including `gradlew.bat` and `gradle\wrapper\gradle-wrapper.properties`) and the pre-populated Gradle wrapper/cache folders.


3. **Restore and Run Offline:** Offline machine.
Transfer the archive, extract the project and `.gradle` cache into their target paths (or set `GRADLE_USER_HOME` to a folder inside the bundle), confirm `JAVA_HOME` points to a valid JDK, and run `.\gradlew.bat <tasks> --offline`.
*Verification:* The build completes with `BUILD SUCCESSFUL` and zero network attempts.


### Practical Caveats to Watch For

* **OS & JDK parity:** Windows `.bat` scripts, native binaries, and JDK versions/architectures should match between machines—especially for Android NDK/SDK tools or native plugins.
* **Missing variants:** If you only ran `assembleDebug` online, `assembleRelease` or unit tests can still fail offline.
* **Alternative to copying `.gradle`:** For repeatable releases, a local Maven/artifact mirror or a pre-built container/VM image is usually cleaner than copying user caches by hand.

------


------


------


------


------
