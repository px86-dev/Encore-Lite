// A model read in updateUIViewController: one change, one update. The library repeats the update itself, so the graph must not
// wait for the view to read again, refresh it three times more and then make the window's content anew (ChatGPT's side menu).
// scripts/test_representable_observed.sh runs it; the library logs its refreshes when /private/var/tmp/encore-log-observation is there.
import Observation
import SwiftUI
import UIKit

final class Model: Observable {
    private let registrar = ObservationRegistrar()
    private var storage = 0
    var number: Int {
        get { registrar.access(self, keyPath: \.number); return storage }
        set { registrar.withMutation(of: self, keyPath: \.number) { storage = newValue } }
    }
}
@MainActor var updates: [Int] = [], bodies: [Int] = [], inner: [Int] = []

struct Inside: View {
    let model: Model
    var body: some View { let n = model.number; let _ = inner.append(n); Text("inside \(n)") }
}
struct Container: UIViewControllerRepresentable {
    let model: Model
    func makeUIViewController(context: Context) -> UIHostingController<Inside> { _ = model.number; return UIHostingController(rootView: Inside(model: model)) }
    func updateUIViewController(_ controller: UIHostingController<Inside>, context: Context) { updates.append(model.number) }
}
/// Reads the model only when it is made. Newer versions update it once more when that changes.
struct MadeOnce: UIViewRepresentable {
    let model: Model
    func makeUIView(context: Context) -> UILabel { let label = UILabel(); label.text = "\(model.number)"; return label }
    func updateUIView(_ label: UILabel, context: Context) { made.append(plain) }
}
@MainActor var made: [Int] = [], plain = 0
struct Page: View {
    let model: Model
    var body: some View { let n = model.number; let _ = bodies.append(n); VStack { Text("page \(n)"); Container(model: model).frame(height: 100) } }
}
struct Alone: View { let model: Model; var body: some View { Container(model: model) } }

@main struct RepresentableObserved {
    @MainActor static func main() {
        func show<V: View>(_ view: V) -> UIWindow {
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
            window.rootViewController = UIHostingController(rootView: view)
            window.isHidden = false
            window.rootViewController!.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            return window
        }
        func refreshes() -> Int {
            ((try? String(contentsOfFile: "/private/var/tmp/encore-observation.txt", encoding: .utf8)) ?? "").components(separatedBy: "\n").filter { $0.hasPrefix("refresh reader=") }.count
        }
        // Read only by the representable and the view inside it.
        let model = Model(), window = show(Alone(model: model))
        updates = []; inner = []
        let before = refreshes()
        model.number = 1
        RunLoop.main.run(until: Date().addingTimeInterval(1.8))
        let first = refreshes() - before
        model.number = 2
        RunLoop.main.run(until: Date().addingTimeInterval(1.8))
        let second = refreshes() - before - first
        print("updates", updates, "view inside", inner, "refreshes", first, second)
        guard updates == [1, 2] else { print("Expected one update for each change"); exit(1) }
        guard inner == [1, 2] else { print("The view inside did not follow"); exit(2) }
        guard first == 1, second == 1 else { print("Expected one refresh for each change, of the view inside"); exit(3) }
        window.isHidden = true
        // A view around it reads the same model.
        let other = Model(), page = show(Page(model: other))
        updates = []; bodies = []
        other.number = 5
        RunLoop.main.run(until: Date().addingTimeInterval(1.8))
        print("page", bodies, "updates", updates)
        guard bodies == [5], updates.last == 5 else { print("The page around it did not follow"); exit(4) }
        page.isHidden = true
        let third = Model(), once = show(MadeOnce(model: third))
        made = []; plain = 7
        let start = refreshes()
        third.number = 9
        RunLoop.main.run(until: Date().addingTimeInterval(1.8))
        print("read when made: updates", made, "refreshes", refreshes() - start)
        guard made == [7], refreshes() == start else { print("Expected one update and no refresh"); exit(5) }
        once.isHidden = true
        print("Representable observed passed")
        exit(0)
    }
}
