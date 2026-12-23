import AppKit
import Testing

@testable import TerminalUI

@MainActor
struct TabCollectionTests {
    private let tabs = (0..<4).map { _ in WorkspaceTab() }

    private func collection(selecting index: Int) -> TabCollection {
        var collection = TabCollection()
        tabs.forEach { collection.insertAfterSelected($0) }
        collection.select(index)
        return collection
    }

    @Test func newTabsOpenNextToTheSelectedOne() {
        var collection = collection(selecting: 1)
        let added = WorkspaceTab()
        collection.insertAfterSelected(added)
        #expect(collection.selectedIndex == 2)
        #expect(collection.current === added)
    }

    @Test func movingKeepsTheSelectedTabSelected() {
        var collection = collection(selecting: 1)
        collection.move(from: 3, to: 0)
        #expect(collection.current === tabs[1])
        #expect(collection.selectedIndex == 2)
        collection.move(from: 0, to: 9)
        #expect(collection.tabs.first === tabs[3])
    }

    @Test func removingAnEarlierTabShiftsTheSelection() {
        var collection = collection(selecting: 2)
        #expect(collection.remove(tabs[0]) == (true, false))
        #expect(collection.current === tabs[2])
        #expect(collection.remove(tabs[0]) == (false, false))
    }

    @Test func removingTheSelectedTabSelectsItsNeighbour() {
        var collection = collection(selecting: 3)
        #expect(collection.remove(tabs[3]) == (true, true))
        #expect(collection.current === tabs[2])
        tabs.prefix(3).forEach { _ = collection.remove($0) }
        #expect(collection.isEmpty)
        #expect(collection.current == nil)
    }

    @Test func cyclingWrapsAround() {
        #expect(collection(selecting: 3).index(cycling: true) == 0)
        #expect(collection(selecting: 0).index(cycling: false) == 3)
    }
}
