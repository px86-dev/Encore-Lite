import _Concurrency

// C: void encore_ios13_async_smoke(void *context,
//                                 void (*completion)(void *context, int32_t status));
// Runs a real task on the staged libswift_Concurrency and reports 0 after Task.yield resumes.
@_cdecl("encore_ios13_async_smoke")
public func encoreIOS13AsyncSmoke(
    _ context: UnsafeMutableRawPointer?,
    _ completion: @escaping @convention(c) (UnsafeMutableRawPointer?, Int32) -> Void
) {
    Task {
        await Task.yield()
        completion(context, 0)
    }
}
