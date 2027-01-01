import SwiftUI

@main
enum TabSettingsTest17 {
    @MainActor static func main() throws {
        precondition(measuredDimension17(74.1, previous: 100, sticky: true, scale: 2) == 100)
        precondition(measuredDimension17(74.1, previous: 100, sticky: false, scale: 2) == 74.5)
        precondition(measuredDimension17(0.3, previous: 0, sticky: false, scale: 2) == 0.5)
        precondition(measuredDimension17(.nan, previous: 42, sticky: false, scale: 3) == 42)
        precondition(measuredDimension17(0, previous: 56, sticky: false, scale: 3) == 56)
        var value = TabViewCustomization()
        precondition(TabViewCustomization(rawValue: "") == value)
        precondition(TabViewCustomization(rawValue: "{}") == value)
        precondition(TabViewCustomization(rawValue: "corrupt") == nil)
        value[tab: "cloud"].tabBarVisibility = .hidden
        value[sidebarVisibility: "cloud"] = .visible
        value[tab: "中文"].tabBarVisibility = .visible
        let saved = value.rawValue
        var copy = try JSONDecoder().decode(TabViewCustomization.self, from: Data(saved.utf8))
        precondition(copy == value)
        precondition(copy[tab: "cloud"].sidebarVisibility == .visible)
        precondition(copy[tab: "cloud"].tabBarVisibility == .hidden)
        precondition(copy[tab: "中文"].tabBarVisibility == .visible)
        copy[tab: "cloud"].tabBarVisibility = .automatic
        precondition(copy[sidebarVisibility: "cloud"] == .visible)
        precondition(value[tab: "cloud"].tabBarVisibility == .hidden)
        copy.resetVisibility()
        precondition(copy == TabViewCustomization())
        let key = UUID().uuidString
        let store = UserDefaults.standard
        defer { store.removeObject(forKey: key) }
        let wrapped = storedTabs17(value, key: key, store: store)
        precondition(wrapped.wrappedValue == value)
        wrapped.wrappedValue = copy
        precondition(storedTabs17(value, key: key, store: store).wrappedValue == copy)
        var order = TabViewCustomization(rawValue: #"{"settings":{"sidebar":{},"bar":{},"sections":{"a":["1","2"],"b":["3"]}}}"#)!
        precondition(order[section: "a"].tabOrder == ["1", "2"])
        order.resetSectionOrder(for: "a")
        precondition(order[sectionID: "a"] == nil && order[sectionID: "b"] == ["3"])
        order.resetSectionOrder()
        precondition(order == TabViewCustomization())
        print("Verified tab preferences, migration, independent visibility, AppStorage and resets")
    }
}
