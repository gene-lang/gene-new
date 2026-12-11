## Select an installed SDK the native C compiler/linker can use on macOS.
## This runs before native derivation planning, so SDKROOT is included in both
## compiler and system-library evidence and inherited by compiler subprocesses.
##
## The choice is a stable fact about the installed toolchain, but finding it
## costs `xcrun` and a trial link per candidate SDK. It is therefore remembered
## in `~/.gene/c-sdk-selection.json` and reused for as long as a stat-only
## stamp of the toolchain and the SDK directory is unchanged, so an ordinary
## start spawns no process for it.
import std/[algorithm, json, os, strutils, times]
import ./digest
when defined(macosx):
  import std/[options, streams, tempfiles]
  import ./process_launch

type SdkLinkProbe* = proc (sdk: string): bool {.closure.}

proc sdkVersion(path: string): seq[int] =
  let name = extractFilename(path)
  if not name.startsWith("MacOSX") or not name.endsWith(".sdk"):
    return @[]
  let version = name[6 ..< name.len - 4]
  if version.len == 0: return @[]
  for part in version.split('.'):
    if part.len == 0 or not part.allCharsInSet({'0'..'9'}): return @[]
    try: result.add parseInt(part)
    except ValueError: return @[]

type SdkSelection* = object
  defaultSdk*: string   ## what `xcrun --show-sdk-path` named
  selected*: string     ## the SDK to export; empty when the default links
  stamp*: string        ## `sdkStamp` of the toolchain that produced it

proc sdkSelectionCachePath*(): string =
  getHomeDir() / ".gene" / "c-sdk-selection.json"

proc sdkStamp*(compiler, defaultSdk: string): string =
  ## Identity of everything the choice depends on, read without starting a
  ## process: the compiler file, which developer directory is selected, and the
  ## names and times of every entry in the directory that holds the SDKs.
  var parts = @["gene-c-sdk-stamp-v1", compiler, getEnv("DEVELOPER_DIR")]
  try: parts.add expandSymlink("/var/db/xcode_select_link")
  except OSError: parts.add ""
  parts.add defaultSdk
  try:
    let info = getFileInfo(compiler)
    parts.add $info.size & ":" & $info.lastWriteTime.toUnix
  except OSError: parts.add ""
  var entries: seq[string]
  try:
    for _, path in walkDir(parentDir(defaultSdk)):
      let info = getFileInfo(path, followSymlink = false)
      entries.add extractFilename(path) & ":" & $info.lastWriteTime.toUnix
  except OSError: discard
  entries.sort()
  parts.add entries.join("\n")
  sha256Hex(parts.join("\0"))

proc readSdkSelection*(path: string): SdkSelection =
  ## An empty `defaultSdk` means there is nothing usable on disk.
  try:
    let node = parseJson(readFile(path))
    if node.kind == JObject and node{"format"}.getInt() == 1:
      result = SdkSelection(defaultSdk: node{"default"}.getStr(),
        selected: node{"selected"}.getStr(), stamp: node{"stamp"}.getStr())
  except CatchableError:
    result = SdkSelection()

proc writeSdkSelection*(path: string, selection: SdkSelection) =
  ## Best effort: a cache that cannot be written only costs the next start a
  ## fresh probe.
  try:
    createDir(parentDir(path))
    let temporary = path & ".tmp-" & $getCurrentProcessId()
    writeFile(temporary, $(%*{"format": 1, "default": selection.defaultSdk,
      "selected": selection.selected, "stamp": selection.stamp}))
    moveFile(temporary, path)
  except CatchableError:
    discard

proc cachedMacSdk*(cachePath, compiler: string): tuple[hit: bool, selected: string] =
  ## The remembered choice, when the toolchain and SDK directory still match
  ## the stamp it was made under and the SDKs it names still exist.
  let cached = readSdkSelection(cachePath)
  if cached.defaultSdk.len == 0 or not dirExists(cached.defaultSdk): return
  if cached.selected.len > 0 and not dirExists(cached.selected): return
  if sdkStamp(compiler, cached.defaultSdk) != cached.stamp: return
  (true, cached.selected)

proc compatibleMacSdk*(explicitSdk, defaultSdk: string,
                       candidates: openArray[string], links: SdkLinkProbe): string =
  ## An explicit SDK is never changed or probed. An empty result means to keep
  ## the working toolchain default, or that no compatible fallback was found.
  if explicitSdk.len > 0: return explicitSdk
  if defaultSdk.len == 0 or links(defaultSdk): return ""
  var ordered: seq[tuple[version: seq[int], path: string]]
  for path in candidates:
    let version = sdkVersion(path)
    if version.len > 0: ordered.add (version, path)
  ordered.sort(proc(a, b: tuple[version: seq[int], path: string]): int =
    for i in 0 ..< max(a.version.len, b.version.len):
      let left = if i < a.version.len: a.version[i] else: 0
      let right = if i < b.version.len: b.version[i] else: 0
      result = cmp(right, left)
      if result != 0: return
    return cmp(a.path, b.path))
  for candidate in ordered:
    if candidate.path != defaultSdk and links(candidate.path):
      return candidate.path

when defined(macosx):
  proc probeStatus(executable: string, args: seq[string],
                   environment = none(seq[string])): tuple[status: int, output: string] =
    # Probe diagnostics stay off the terminal. A stuck compiler cannot stall
    # package planning indefinitely; only the real build reports its errors.
    let process = launchProcess(executable, args, environment = environment,
                                mergeStderr = true, ownGroup = true)
    try:
      result.status = process.waitForExit(5_000)
      if result.status == -1:
        process.killGroup()
        discard process.waitForExit()
      else:
        result.output = process.outputStream.readAll()
    finally:
      process.close()

proc ensureCompatibleMacSdk*(compiler: string, cachePath = "") =
  ## Export a working `SDKROOT` when none is set. With a `cachePath`, a choice
  ## made earlier under an unchanged toolchain is reused with no process spawned
  ## and nothing printed; otherwise the SDKs are probed and the result saved.
  when defined(macosx):
    if getEnv("SDKROOT").len > 0 or compiler.len == 0 or not fileExists(compiler):
      return
    if cachePath.len > 0:
      let cached = cachedMacSdk(cachePath, compiler)
      if cached.hit:
        if cached.selected.len > 0: putEnv("SDKROOT", cached.selected)
        return
    try:
      let discovered = probeStatus("/usr/bin/xcrun", @["--show-sdk-path"])
      if discovered.status != 0: return
      let defaultSdk = discovered.output.strip()
      if defaultSdk.len == 0 or not dirExists(defaultSdk): return
      var candidates: seq[string]
      for kind, path in walkDir(parentDir(defaultSdk)):
        if kind in {pcDir, pcLinkToDir}: candidates.add path
      let scratch = createTempDir("gene-c-sdk-", "")
      defer: removeDir(scratch)
      let source = scratch / "probe.c"
      let output = scratch / "probe"
      writeFile(source, "int main(void) { return 0; }\n")
      let links: SdkLinkProbe = proc(sdk: string): bool =
        var environment: seq[string]
        for key, value in envPairs():
          if key != "SDKROOT": environment.add key & "=" & value
        environment.add "SDKROOT=" & sdk
        probeStatus(compiler, @[source, "-o", output], some(environment)).status == 0
      let selected = compatibleMacSdk("", defaultSdk, candidates, links)
      if cachePath.len > 0:
        writeSdkSelection(cachePath, SdkSelection(defaultSdk: defaultSdk,
          selected: selected, stamp: sdkStamp(compiler, defaultSdk)))
      if selected.len > 0:
        putEnv("SDKROOT", selected)
        stderr.writeLine("Using compatible macOS SDK for native builds: " & selected)
    except OSError, IOError:
      # Preserve the ordinary build/fallback path if discovery is unavailable.
      discard
  else:
    discard
