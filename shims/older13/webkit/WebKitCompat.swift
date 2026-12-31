// WebKit Swift overlay method missing on iOS 13.1.
// Module EncoreWebKit13, module-abi-name WebKit.
import Foundation
import WebKit

extension WKWebView {
    @_silgen_name("$sSo9WKWebViewC6WebKitE18evaluateJavaScript_2inAE17completionHandlerySS_So11WKFrameInfoCSgSo14WKContentWorldCys6ResultOyyps5Error_pGcSgtF")
    public func _encoreEvaluateJavaScript(
        _ javaScript: String,
        in frame: AnyObject?,
        in contentWorld: AnyObject,
        completionHandler: ((Result<Any, Error>) -> Void)? = nil
    ) {
        _ = frame
        _ = contentWorld
        self.evaluateJavaScript(javaScript) { value, error in
            guard let completionHandler = completionHandler else { return }
            if let error = error {
                completionHandler(.failure(error))
            } else {
                completionHandler(.success(value as Any))
            }
        }
    }
}
