// SPDX-License-Identifier: BSD-2-Clause
// Swift objects under the libobjc under test: retain/release of Swift classes goes through the runtime's swift_retain path.
import Foundation
import ObjectiveC

class Plain { let n: Int; init(_ n: Int) { self.n = n } ; deinit { gone += 1 } }
class Sub: NSObject { @objc dynamic func f() -> Int { 1 } }
var gone = 0
var di = Dl_info()
dladdr(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "class_getName"), &di)
print("loaded \(String(cString: di.dli_fname))")
autoreleasepool {
	let a = NSMutableArray()
	for i in 0..<1000 { a.add(Plain(i)) }		// NSArray retains Swift objects through objc_retain
	print("count \(a.count) last \((a.lastObject as! Plain).n)")
}
print("deinits \(gone)")
let s = Sub()
let m = class_getInstanceMethod(Sub.self, #selector(Sub.f))!
let b: @convention(block) (AnyObject) -> Int = { _ in 2 }
method_setImplementation(m, imp_implementationWithBlock(b))
print("swizzled \(s.f()) name \(String(cString: class_getName(Plain.self)).hasSuffix("Plain"))")
print("done")
