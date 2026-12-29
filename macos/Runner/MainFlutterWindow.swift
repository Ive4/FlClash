import Cocoa
import FlutterMacOS
import ObjectiveC.runtime
import QuartzCore

private typealias EngineVoidCallback = @convention(c) (UnsafeMutableRawPointer?) -> Void

private final class EngineCallbackTable {
    private let lock = NSLock()
    private var nextID: UInt = 1
    private var callbacks: [UInt: () -> Void] = [:]

    func register(_ block: @escaping () -> Void, timeoutMs: Int = 150) -> UnsafeMutableRawPointer? {
        lock.lock()
        var token = nextID
        if token == 0 {
            token = 1
        }
        nextID = token &+ 1
        callbacks[token] = block
        lock.unlock()

        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(timeoutMs)) { [weak self] in
            self?.take(token)?()
        }
        return UnsafeMutableRawPointer(bitPattern: token)
    }

    func take(_ token: UInt) -> (() -> Void)? {
        lock.lock()
        let block = callbacks.removeValue(forKey: token)
        lock.unlock()
        return block
    }

    func fire(_ token: UInt) {
        guard let block = take(token) else {
            return
        }
        DispatchQueue.main.async(execute: block)
    }
}

private func engineVoidCallback(_ userData: UnsafeMutableRawPointer?) {
    guard let userData else {
        return
    }
    MainFlutterWindow.callbackTable.fire(UInt(bitPattern: userData))
}

final class SRGBFlutterDartProject: FlutterDartProject {
    @objc(enableWideGamut)
    func enableWideGamut() -> Bool {
        false
    }

    @objc(ICUDataPath)
    func icuDataPath() -> String? {
        Bundle(for: FlutterDartProject.self).path(forResource: "icudtl.dat", ofType: nil)
    }
}

class MainFlutterWindow: NSWindow {
    fileprivate static let callbackTable = EngineCallbackTable()
    private static let sendWindowMetricsProcIndex = 8
    private static let postRenderThreadTaskProcIndex = 26
    private static let notifyLowMemoryProcIndex = 32

    private var hiddenAtLaunch = false
    private var metricsZeroed = false
    private var reclaimGeneration: UInt64 = 0
    private weak var flutterViewController: FlutterViewController?
    private var memoryReclaimChannel: FlutterMethodChannel?

    override func awakeFromNib() {
        let flutterViewController = FlutterViewController(project: SRGBFlutterDartProject())
        let windowFrame = self.frame
        self.contentViewController = flutterViewController
        self.setFrame(windowFrame, display: true)
        self.flutterViewController = flutterViewController

        RegisterGeneratedPlugins(registry: flutterViewController)
        registerMemoryReclaimChannel(for: flutterViewController)
        super.awakeFromNib()
    }

    private func registerMemoryReclaimChannel(for flutterViewController: FlutterViewController) {
        let channel = FlutterMethodChannel(
            name: "com.follow.clash/memory_reclaim",
            binaryMessenger: flutterViewController.engine.binaryMessenger
        )
        channel.setMethodCallHandler { [weak self, weak flutterViewController] call, result in
            guard let self, let flutterViewController else {
                result(nil)
                return
            }
            switch call.method {
            case "shrinkSurface":
                if self.isVisible {
                    result(false)
                    return
                }
                self.reclaimGeneration &+= 1
                self.metricsZeroed = true
                self.sendWindowMetrics(for: flutterViewController, width: 1, height: 1)
                result(true)
            case "releaseSurface":
                if self.isVisible {
                    result(nil)
                    return
                }
                if !self.metricsZeroed {
                    self.reclaimGeneration &+= 1
                    self.metricsZeroed = true
                    self.sendWindowMetrics(for: flutterViewController, width: 1, height: 1)
                }
                let generation = self.reclaimGeneration
                let finishRelease = { [weak self, weak flutterViewController] in
                    guard let self, let flutterViewController,
                          !self.isVisible,
                          self.metricsZeroed,
                          self.reclaimGeneration == generation else {
                        result(nil)
                        return
                    }
                    self.sendWindowMetrics(for: flutterViewController, width: 0, height: 0)
                    Self.flushFlutterSurfaces(for: flutterViewController)
                    Self.notifyEngineLowMemory(flutterViewController.engine)
                    Self.waitForRenderThread(flutterViewController.engine) { [weak self, weak flutterViewController] in
                        if let self, let flutterViewController,
                           !self.isVisible,
                           self.metricsZeroed,
                           self.reclaimGeneration == generation {
                            Self.flushFlutterSurfaces(for: flutterViewController)
                            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(35)) { [weak self, weak flutterViewController] in
                                guard let self, let flutterViewController,
                                      !self.isVisible,
                                      self.metricsZeroed,
                                      self.reclaimGeneration == generation else {
                                    return
                                }
                                Self.flushFlutterSurfaces(for: flutterViewController)
                            }
                            Self.reclaimMallocMemory()
                        }
                        result(nil)
                    }
                }
                Self.waitForRenderThread(flutterViewController.engine, completion: finishRelease)
            case "restoreSurface":
                self.restoreWindowMetricsIfNeeded(for: flutterViewController)
                result(nil)
            case "reclaimMemory":
                let generation = self.reclaimGeneration
                if !self.isVisible {
                    if self.metricsZeroed {
                        self.sendWindowMetrics(for: flutterViewController, width: 0, height: 0)
                    }
                    Self.flushFlutterSurfaces(for: flutterViewController)
                    Self.notifyEngineLowMemory(flutterViewController.engine)
                    Self.waitForRenderThread(flutterViewController.engine) { [weak self, weak flutterViewController] in
                        if let self, let flutterViewController,
                           !self.isVisible,
                           self.reclaimGeneration == generation {
                            Self.flushFlutterSurfaces(for: flutterViewController)
                        }
                        Self.reclaimMallocMemory()
                        result(nil)
                    }
                } else {
                    Self.flushFlutterBackBuffers(for: flutterViewController)
                    Self.notifyEngineLowMemory(flutterViewController.engine)
                    Self.waitForRenderThread(flutterViewController.engine) { [weak self, weak flutterViewController] in
                        if let self, let flutterViewController,
                           self.reclaimGeneration == generation {
                            Self.flushFlutterBackBuffers(for: flutterViewController)
                        }
                        Self.reclaimMallocMemory()
                        result(nil)
                    }
                }
            default:
                result(FlutterMethodNotImplemented)
            }
        }
        memoryReclaimChannel = channel
    }

    private func sendWindowMetrics(for viewController: FlutterViewController, width: UInt64, height: UInt64) {
        guard let (cEngine, procTable) = Self.engineHandles(for: viewController.engine),
              let fnPtr = Self.procEntry(procTable, index: Self.sendWindowMetricsProcIndex) else {
            return
        }
        let scale = max(Double(self.backingScaleFactor), 1.0)
        let displayID = (self.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint64Value ?? 0
        var event = [UInt64](repeating: 0, count: 17)
        // FlutterWindowMetricsEvent is 136 bytes (0x88) in the C ABI.
        event[0] = 136
        event[1] = width
        event[2] = height
        event[3] = scale.bitPattern
        event[10] = displayID
        event[11] = UInt64(bitPattern: viewController.viewIdentifier)
        event[13] = width
        event[14] = height
        event[15] = width
        event[16] = height
        typealias SendWindowMetrics = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> Int32
        let send = unsafeBitCast(fnPtr, to: SendWindowMetrics.self)
        event.withUnsafeBytes { buffer in
            if let baseAddress = buffer.baseAddress {
                _ = send(cEngine, baseAddress)
            }
        }
    }

    private func restoreWindowMetricsIfNeeded(for viewController: FlutterViewController) {
        reclaimGeneration &+= 1
        guard metricsZeroed else {
            return
        }
        metricsZeroed = false
        Self.callObjectArgVoid(
            viewController.engine,
            selector: "updateWindowMetricsForViewController:",
            argument: viewController
        )
    }

    private static func procEntry(_ procTable: UnsafeRawPointer, index: Int) -> UnsafeRawPointer? {
        let structSize = procTable.load(as: Int.self)
        let pointerStride = MemoryLayout<UnsafeRawPointer>.stride
        let offset = index * pointerStride
        guard structSize >= offset + pointerStride else {
            return nil
        }
        return procTable.advanced(by: offset).load(as: UnsafeRawPointer?.self)
    }

    private static func waitForRenderThread(_ engine: FlutterEngine, completion: @escaping () -> Void) {
        guard let (cEngine, procTable) = engineHandles(for: engine),
              let postPtr = procEntry(procTable, index: postRenderThreadTaskProcIndex) else {
            DispatchQueue.main.async(execute: completion)
            return
        }
        typealias PostRenderThreadTask = @convention(c) (UnsafeMutableRawPointer, EngineVoidCallback, UnsafeMutableRawPointer?) -> Int32
        let post = unsafeBitCast(postPtr, to: PostRenderThreadTask.self)
        let token = callbackTable.register(completion)
        if post(cEngine, engineVoidCallback, token) != 0, let token {
            callbackTable.fire(UInt(bitPattern: token))
        }
    }

    private static func reclaimMallocMemory() {
        _ = malloc_zone_pressure_relief(nil, 0)
        if #available(macOS 26.0, *) {
            guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "mach_vm_deferred_reclamation_buffer_flush") else {
                return
            }
            typealias FlushFn = @convention(c) (
                mach_port_t,
                UInt32,
                UnsafeMutablePointer<UInt64>,
                UnsafeMutablePointer<UInt64>
            ) -> kern_return_t
            let flush = unsafeBitCast(symbol, to: FlushFn.self)
            var bytesReclaimed: UInt64 = 0
            var nextDeadline: UInt64 = 0
            _ = flush(mach_task_self_, UInt32.max, &bytesReclaimed, &nextDeadline)
        }
    }

    private static func methodIMP(_ target: AnyObject, selector name: String) -> (Selector, IMP)? {
        let selector = NSSelectorFromString(name)
        guard let cls = object_getClass(target),
              class_respondsToSelector(cls, selector),
              let imp = class_getMethodImplementation(cls, selector) else {
            return nil
        }
        return (selector, imp)
    }

    private static func callObjectGetter(_ target: AnyObject, selector name: String) -> AnyObject? {
        guard let (selector, imp) = methodIMP(target, selector: name) else {
            return nil
        }
        typealias Function = @convention(c) (UnsafeMutableRawPointer, Selector) -> UnsafeMutableRawPointer?
        let fn = unsafeBitCast(imp, to: Function.self)
        return fn(Unmanaged.passUnretained(target).toOpaque(), selector)
            .map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() }
    }

    private static func callBoolGetter(_ target: AnyObject, selector name: String) -> Bool {
        guard let (selector, imp) = methodIMP(target, selector: name) else {
            return false
        }
        typealias Function = @convention(c) (UnsafeMutableRawPointer, Selector) -> ObjCBool
        let fn = unsafeBitCast(imp, to: Function.self)
        return fn(Unmanaged.passUnretained(target).toOpaque(), selector).boolValue
    }

    private static func callRawPointerGetter(_ target: AnyObject, selector name: String) -> UnsafeRawPointer? {
        guard let (selector, imp) = methodIMP(target, selector: name) else {
            return nil
        }
        typealias Function = @convention(c) (UnsafeMutableRawPointer, Selector) -> UnsafeRawPointer?
        let fn = unsafeBitCast(imp, to: Function.self)
        return fn(Unmanaged.passUnretained(target).toOpaque(), selector)
    }

    private static func callVoid(_ target: AnyObject, selector name: String) {
        guard let (selector, imp) = methodIMP(target, selector: name) else {
            return
        }
        typealias Function = @convention(c) (UnsafeMutableRawPointer, Selector) -> Void
        let fn = unsafeBitCast(imp, to: Function.self)
        fn(Unmanaged.passUnretained(target).toOpaque(), selector)
    }

    private static func callObjectArgVoid(_ target: AnyObject, selector name: String, argument: AnyObject) {
        guard let (selector, imp) = methodIMP(target, selector: name) else {
            return
        }
        typealias Function = @convention(c) (UnsafeMutableRawPointer, Selector, UnsafeMutableRawPointer) -> Void
        let fn = unsafeBitCast(imp, to: Function.self)
        fn(
            Unmanaged.passUnretained(target).toOpaque(),
            selector,
            Unmanaged.passUnretained(argument).toOpaque()
        )
    }

    private static func flushFlutterBackBuffers(for viewController: FlutterViewController) {
        autoreleasepool {
            guard let flutterView = callObjectGetter(viewController, selector: "flutterView"),
                  let surfaceManager = callObjectGetter(flutterView, selector: "surfaceManager"),
                  let cache = callObjectGetter(surfaceManager, selector: "backBufferCache") else {
                return
            }
            callVoid(cache, selector: "flush")
        }
    }

    private static func flushFlutterSurfaces(for viewController: FlutterViewController) {
        autoreleasepool {
            guard let flutterView = callObjectGetter(viewController, selector: "flutterView"),
                  let surfaceManager = callObjectGetter(flutterView, selector: "surfaceManager") else {
                return
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            callObjectArgVoid(surfaceManager, selector: "commit:", argument: NSArray())
            if let cache = callObjectGetter(surfaceManager, selector: "backBufferCache") {
                callVoid(cache, selector: "flush")
            }
            CATransaction.commit()
            CATransaction.flush()
        }
    }

    private static func engineHandles(for engine: FlutterEngine) -> (UnsafeMutableRawPointer, UnsafeRawPointer)? {
        guard callBoolGetter(engine, selector: "running"),
              let engineClass = object_getClass(engine),
              let ivar = class_getInstanceVariable(engineClass, "_engine"),
              let encoding = ivar_getTypeEncoding(ivar),
              String(cString: encoding).contains("_FlutterEngine") else {
            return nil
        }
        let cEnginePtr = Unmanaged.passUnretained(engine)
            .toOpaque()
            .advanced(by: ivar_getOffset(ivar))
            .load(as: UnsafeMutableRawPointer?.self)
        guard let cEngine = cEnginePtr,
              let procTable = callRawPointerGetter(engine, selector: "embedderAPI") else {
            return nil
        }
        return (cEngine, procTable)
    }

    private static func notifyEngineLowMemory(_ engine: FlutterEngine) {
        guard let (cEngine, procTable) = engineHandles(for: engine),
              let fnPtr = procEntry(procTable, index: notifyLowMemoryProcIndex) else {
            return
        }
        typealias NotifyLowMemory = @convention(c) (UnsafeMutableRawPointer) -> Int32
        let notify = unsafeBitCast(fnPtr, to: NotifyLowMemory.self)
        _ = notify(cEngine)
    }
    override public func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        if place != .out, metricsZeroed, let vc = flutterViewController {
            restoreWindowMetricsIfNeeded(for: vc)
        }
        super.order(place, relativeTo: otherWin)
        // Only the first order hides the window, which Dart shows once it is configured.
        if !hiddenAtLaunch {
            hiddenAtLaunch = true
            setIsVisible(false)
        }
    }
}
