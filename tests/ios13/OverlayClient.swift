// Compile independently against the SDK so this exercises Apple's import names.
import Foundation
import SwiftUI

public func dateText(_ date: Date) -> String {
    date.formatted(date: .abbreviated, time: .omitted)
}

public func plainText(_ value: AttributedString) -> String {
    String(value.characters)
}

@MainActor
public func badgeView<V: View>(_ view: V, _ label: Text, _ count: Int) -> some View {
    view.accessibilityLabel(label).accessibilityHidden(false).badge(count)
}

@MainActor
public func presentation(_ values: EnvironmentValues) -> Bool {
    values.isPresented
}

@MainActor
public func stack(_ label: Text) -> some View {
    LazyVStack(alignment: .leading, spacing: 8, pinnedViews: []) { label }
}

@MainActor
public func booleanFocus<V: View>(_ view: V, _ flag: FocusState<Bool>.Binding) -> some View {
    view.focused(flag)
}

@MainActor
public func selectedFocus<V: View>(_ view: V, _ field: FocusState<Int?>.Binding) -> some View {
    view.focused(field, equals: 1)
}

// These functions are compiled only. No network, payment or file operations run.
import StoreKit
import UniformTypeIdentifiers
import MapKit
import CoreData

public func documentKinds(_ custom: String) -> [UTType] {
    [.json, .image, .archive, .rawImage, .text, .data, UTType(importedAs: custom, conformingTo: .data)]
}

public func importDocuments<V: View>(_ view: V, _ flag: Binding<Bool>) -> some View {
    view.fileImporter(isPresented: flag, allowedContentTypes: [.json], allowsMultipleSelection: true) { _ in }
}

public func moveDocument<V: View>(_ view: V, _ flag: Binding<Bool>, _ url: URL) -> some View {
    view.fileMover(isPresented: flag, file: url) { _ in }
}

public func offer(_ product: Product) -> (String, String, String, Decimal) {
    (product.id, product.displayName, product.displayPrice, product.price)
}

public func catalog(_ ids: [String]) async throws -> [Product] {
    try await Product.products(for: ids)
}

public func transactionID(_ transaction: StoreKit.Transaction) -> (String, UInt64) {
    (transaction.productID, transaction.originalID)
}

public func scrolling<V: View>(_ view: V, _ destination: Int) -> some View {
    ScrollViewReader { proxy in
        view.onAppear { proxy.scrollTo(destination, anchor: .center) }
    }
}

public func mapModes() -> MapInteractionModes {
    [.zoom, .pan]
}

public func contextValue(_ context: NSManagedObjectContext, _ block: () throws -> Int) throws -> Int {
    try context.performAndWait(block)
}
