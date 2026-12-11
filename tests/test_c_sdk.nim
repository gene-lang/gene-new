import gene/c_sdk
import std/[os, tempfiles, unittest]

suite "native macOS SDK selection":
  test "respects an explicitly configured SDK without probing":
    var calls = 0
    let probe: SdkLinkProbe = proc(sdk: string): bool =
      inc calls
      false
    check compatibleMacSdk("/custom/sdk", "/sdks/MacOSX27.0.sdk",
      ["/sdks/MacOSX26.5.sdk"], probe) == "/custom/sdk"
    check calls == 0

  test "leaves a working default unchanged":
    var calls: seq[string]
    let probe: SdkLinkProbe = proc(sdk: string): bool =
      calls.add sdk
      true
    check compatibleMacSdk("", "/sdks/MacOSX27.0.sdk",
      ["/sdks/MacOSX26.5.sdk"], probe) == ""
    check calls == @["/sdks/MacOSX27.0.sdk"]

  test "chooses the newest SDK that actually links, using numeric versions":
    var calls: seq[string]
    let probe: SdkLinkProbe = proc(sdk: string): bool =
      calls.add sdk
      sdk in ["/sdks/MacOSX26.5.sdk", "/sdks/MacOSX26.10.sdk"]
    check compatibleMacSdk("", "/sdks/MacOSX.sdk",
      ["/sdks/MacOSX26.5.sdk", "/sdks/MacOSX26.4.sdk",
       "/sdks/MacOSX27.0.sdk", "/sdks/MacOSX26.10.sdk",
       "/sdks/MacOSXinvalid.sdk"], probe) == "/sdks/MacOSX26.10.sdk"
    check calls == @["/sdks/MacOSX.sdk", "/sdks/MacOSX27.0.sdk",
                     "/sdks/MacOSX26.10.sdk"]

  test "keeps ordinary build failure when no installed SDK works":
    let probe: SdkLinkProbe = proc(sdk: string): bool = false
    check compatibleMacSdk("", "/sdks/MacOSX27.0.sdk",
      ["/sdks/MacOSX26.5.sdk"], probe) == ""

  test "does not probe when discovery did not find a default":
    var calls = 0
    let probe: SdkLinkProbe = proc(sdk: string): bool =
      inc calls
      true
    check compatibleMacSdk("", "", ["/sdks/MacOSX26.5.sdk"], probe) == ""
    check calls == 0

suite "native macOS SDK selection cache":
  var root = ""
  var sdks = ""
  var compiler = ""
  var cache = ""

  proc remember(selected: string) =
    writeSdkSelection(cache, SdkSelection(defaultSdk: sdks / "MacOSX.sdk",
      selected: selected, stamp: sdkStamp(compiler, sdks / "MacOSX.sdk")))

  setup:
    root = createTempDir("gene-c-sdk-cache-", "")
    sdks = root / "sdks"
    createDir(sdks / "MacOSX.sdk")
    createDir(sdks / "MacOSX26.5.sdk")
    compiler = root / "cc"
    writeFile(compiler, "#!/bin/sh\n")
    cache = root / "selection.json"

  teardown:
    removeDir(root)

  test "reuses a remembered choice while the toolchain is unchanged":
    remember(sdks / "MacOSX26.5.sdk")
    check cachedMacSdk(cache, compiler) == (true, sdks / "MacOSX26.5.sdk")

  test "remembers that the default works, which needs no SDKROOT at all":
    remember("")
    check cachedMacSdk(cache, compiler) == (true, "")

  test "forgets the choice when an SDK is installed":
    remember(sdks / "MacOSX26.5.sdk")
    createDir(sdks / "MacOSX27.0.sdk")
    check not cachedMacSdk(cache, compiler).hit

  test "forgets the choice when the selected SDK is removed":
    remember(sdks / "MacOSX26.5.sdk")
    removeDir(sdks / "MacOSX26.5.sdk")
    check not cachedMacSdk(cache, compiler).hit

  test "forgets the choice when the compiler changes":
    remember(sdks / "MacOSX26.5.sdk")
    writeFile(compiler, "#!/bin/sh\nexec clang \"$@\"\n")
    check not cachedMacSdk(cache, compiler).hit

  test "is a miss for a missing, corrupt or unrelated file":
    check not cachedMacSdk(cache, compiler).hit
    writeFile(cache, "{not json")
    check not cachedMacSdk(cache, compiler).hit
    writeFile(cache, "{\"format\": 2, \"default\": \"x\", \"selected\": \"\", \"stamp\": \"y\"}")
    check not cachedMacSdk(cache, compiler).hit

  test "a failed write leaves no cache and does not raise":
    writeSdkSelection(root / "cc" / "selection.json",
      SdkSelection(defaultSdk: "x", selected: "", stamp: "y"))
    check not cachedMacSdk(root / "cc" / "selection.json", compiler).hit
