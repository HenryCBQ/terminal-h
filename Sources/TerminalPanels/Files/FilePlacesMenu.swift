import AppKit
import InterfaceKit

@MainActor
enum FilePlacesMenu {
    private struct Place {
        let title: String
        let symbol: String
        let path: String
    }

    static func make(current: String?, onChoose: @escaping (String) -> Void) -> NSMenu {
        let menu = NSMenu()
        func add(_ place: Place) {
            let item = menu.add(place.title) { onChoose(place.path) }
            item.image = PanelStyle.symbol(place.symbol, description: place.title)
            item.toolTip = place.path
            item.state = place.path == current ? .on : .off
        }
        userFolders.forEach(add)
        menu.addItem(.separator())
        menu.addLabel(FilesPanelCopy.volumes)
        add(Place(title: FilesPanelCopy.rootDisk, symbol: "internaldrive", path: "/"))
        mountedVolumes.forEach(add)
        return menu
    }

    private static var userFolders: [Place] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            Place(title: FilesPanelCopy.home, symbol: "house", path: home.path),
            Place(
                title: FilesPanelCopy.desktop, symbol: "menubar.dock.rectangle",
                path: home.appendingPathComponent("Desktop").path),
            Place(title: FilesPanelCopy.documents, symbol: "doc", path: home.appendingPathComponent("Documents").path),
            Place(
                title: FilesPanelCopy.downloads, symbol: "arrow.down.circle",
                path: home.appendingPathComponent("Downloads").path),
        ]
    }

    private static var mountedVolumes: [Place] {
        let keys: Set<URLResourceKey> = [.volumeLocalizedNameKey, .volumeIsRemovableKey, .volumeIsEjectableKey]
        let urls =
            FileManager.default.mountedVolumeURLs(
                includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []
        return urls.filter { $0.path.hasPrefix("/Volumes/") }.map { url in
            let values = try? url.resourceValues(forKeys: keys)
            let isRemovable = values?.volumeIsRemovable == true || values?.volumeIsEjectable == true
            return Place(
                title: values?.volumeLocalizedName ?? url.lastPathComponent,
                symbol: isRemovable ? "externaldrive" : "internaldrive", path: url.path)
        }
    }
}
