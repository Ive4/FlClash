import Cocoa
import FlutterMacOS
import ObjectiveC.runtime
import QuartzCore

class MainFlutterWindow: NSWindow {
    private var hiddenAtLaunch = false
    private var metricsZeroed = false
    private weak var flutterViewController: FlutterViewController?
    private var memoryReclaimChannel: FlutterMethodChannel?

    override func awakeFromNib() {
        let flutterViewController = FlutterViewController()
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
            case "releaseSurface":
                if !self.isVisible {
                    self.sendZeroWindowMetrics(for: flutterViewController)
                    self.metricsZeroed = true
                    Self.flushFlutterSurfaces(for: flutterViewController)
                    Self.notifyEngineLowMemory(flutterViewController.engine)
                    Self.reclaimMallocMemory()
                }
                result(nil)
            case "restoreSurface":
                self.restoreWindowMetricsIfNeeded(for: flutterViewController)
                result(nil)
            case "reclaimMemory":
                if !self.isVisible {
                    Self.flushFlutterSurfaces(for: flutterViewController)
                    Self.notifyEngineLowMemory(flutterViewController.engine)
                }
                Self.reclaimMallocMemory()
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
        memoryReclaimChannel = channel
    }

    private func sendZeroWindowMetrics(for viewController: FlutterViewController) {
        guard let (cEngine, procTable) = Self.engineHandles(for: viewController.engine) else {
            return
        }
        let structSize = procTable.load(as: Int.self)
        let pointerStride = MemoryLayout<UnsafeRawPointer>.stride
        // Index 8 in FlutterEngineProcTable is SendWindowMetricsEvent.
        let sendOffset = 8 * pointerStride
        guard structSize >= sendOffset + pointerStride,
              let fnPtr = procTable.advanced(by: sendOffset).load(as: UnsafeRawPointer?.self) else {
            return
        }
        let scale = max(Double(self.backingScaleFactor), 1.0)
        let displayID = (self.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint64Value ?? 0
        var event = [UInt64](repeating: 0, count: 17)
        // FlutterWindowMetricsEvent is 136 bytes (0x88) in the C ABI.
        event[0] = 136
        event[3] = scale.bitPattern
        event[10] = displayID
        event[11] = UInt64(bitPattern: viewController.viewIdentifier)
        typealias SendWindowMetrics = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> Int32
        let send = unsafeBitCast(fnPtr, to: SendWindowMetrics.self)
        event.withUnsafeBytes { buffer in
            if let baseAddress = buffer.baseAddress {
                _ = send(cEngine, baseAddress)
            }
        }
    }

    private func restoreWindowMetricsIfNeeded(for viewController: FlutterViewController) {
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
        guard let (cEngine, procTable) = engineHandles(for: engine) else {
            return
        }
        let structSize = procTable.load(as: Int.self)
        let pointerStride = MemoryLayout<UnsafeRawPointer>.stride
        // Index 32 in FlutterEngineProcTable is NotifyLowMemoryWarning.
        let notifyOffset = 32 * pointerStride
        guard structSize >= notifyOffset + pointerStride else {
            return
        }
        guard let fnPtr = procTable
            .advanced(by: notifyOffset)
            .load(as: UnsafeRawPointer?.self) else {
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
