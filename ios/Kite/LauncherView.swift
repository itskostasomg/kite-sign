import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class LauncherController: UIHostingController<LauncherView>, UIDocumentPickerDelegate,
                                PHPickerViewControllerDelegate {
    static weak var current: LauncherController?
    private var iconTarget: WebApp?

    init() {
        super.init(rootView: LauncherView(library: Library.shared))
        LauncherController.current = self
    }

    @objc required dynamic init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    func launch(_ app: WebApp) {
        let open = { [weak self] in
            guard let self else { return }
            let player = PlayerViewController(app: app)
            player.modalPresentationStyle = .fullScreen
            player.modalTransitionStyle = .crossDissolve
            self.present(player, animated: true)
        }
        if let presented = presentedViewController {
            presented.dismiss(animated: false, completion: open)
        } else {
            open()
        }
    }

    // MARK: Pickers
    //
    // These are plain UIKit pickers on purpose. SwiftUI's .fileImporter sharing a view with
    // other presentation modifiers can show the picker but never call back, so "Open" did nothing.

    func pickFiles(folders: Bool) {
        let picker: UIDocumentPickerViewController
        if folders {
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
            picker.allowsMultipleSelection = false
        } else {
            var types: [UTType] = [.html, .zip]
            if let pkzip = UTType("com.pkware.zip-archive") { types.append(pkzip) }
            // asCopy hands us a private copy, so iCloud files and permissions just work.
            picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
            picker.allowsMultipleSelection = true
        }
        picker.delegate = self
        presentWhenFree(picker)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        // Let the picker finish closing first, so any message about the import can show.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            Library.shared.importAll(urls)
        }
    }

    func pickIcon(for app: WebApp) {
        iconTarget = app
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        presentWhenFree(picker)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let target = iconTarget, let provider = results.first?.itemProvider else { return }
        provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
            guard let data else { return }
            DispatchQueue.main.async {
                Library.shared.setIcon(data, for: target)
            }
        }
    }

    /// Menus and context menus are still animating away when their buttons fire.
    private func presentWhenFree(_ controller: UIViewController) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            if let presented = self.presentedViewController {
                presented.dismiss(animated: false) { self.present(controller, animated: true) }
            } else {
                self.present(controller, animated: true)
            }
        }
    }

    func launch(id: String) {
        Library.shared.reload()
        if let app = Library.shared.app(withID: id) {
            launch(app)
        } else {
            Library.shared.message = "That app isn't in Kite anymore."
        }
    }
}

struct LauncherView: View {
    @ObservedObject var library: Library

    @State private var showAddSite = false
    @State private var siteName = ""
    @State private var siteAddress = ""

    @State private var renameTarget: WebApp?
    @State private var showRename = false
    @State private var renameText = ""

    @State private var deleteTarget: WebApp?
    @State private var showDelete = false


    private let columns = [GridItem(.adaptive(minimum: 84, maximum: 112), spacing: 16, alignment: .top)]

    var body: some View {
        NavigationStack {
            ScrollView {
                if library.apps.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(library.apps) { app in
                            AppTile(app: app)
                                .onTapGesture { LauncherController.current?.launch(app) }
                                .contextMenu { menu(for: app) }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)

                    Text("Hold three fingers on the screen to leave an app.")
                        .font(.footnote)
                        .foregroundColor(Color(white: 0.4))
                        .padding(.top, 36)
                        .padding(.bottom, 24)
                }
            }
            .refreshable { library.reload() }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Kite")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { addMenu }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = library.toast {
                Text(toast)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color(white: 0.16)))
                    .padding(.bottom, 28)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeOut(duration: 0.25), value: library.toast)
        .preferredColorScheme(.dark)
        .alert("Add Website", isPresented: $showAddSite) {
            TextField("Name", text: $siteName)
            TextField("example.com", text: $siteAddress)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                do {
                    try library.addWebsite(name: siteName, address: siteAddress)
                } catch {
                    library.message = error.localizedDescription
                }
            }
        } message: {
            Text("It opens full screen like everything else, with no Safari bars.")
        }
        .alert("Rename", isPresented: $showRename) {
            TextField("Name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if let target = renameTarget { library.rename(target, to: renameText) }
            }
        }
        .confirmationDialog("Delete \(deleteTarget?.name ?? "")?", isPresented: $showDelete,
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let target = deleteTarget { library.delete(target) }
            }
        } message: {
            Text("Its files and anything it saved will be removed.")
        }
        .alert("Kite", isPresented: Binding(
            get: { library.message != nil },
            set: { if !$0 { library.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(library.message ?? "")
        }
    }

    private var addMenu: some View {
        Menu {
            Button {
                LauncherController.current?.pickFiles(folders: false)
            } label: {
                Label("Import HTML or Zip", systemImage: "doc.badge.plus")
            }
            Button {
                LauncherController.current?.pickFiles(folders: true)
            } label: {
                Label("Import Folder", systemImage: "folder.badge.plus")
            }
            Button {
                siteName = ""
                siteAddress = ""
                showAddSite = true
            } label: {
                Label("Add Website", systemImage: "globe")
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 17, weight: .semibold))
        }
    }

    @ViewBuilder
    private func menu(for app: WebApp) -> some View {
        Button {
            renameTarget = app
            renameText = app.name
            showRename = true
        } label: {
            Label("Rename", systemImage: "pencil")
        }

        Button {
            LauncherController.current?.pickIcon(for: app)
        } label: {
            Label("Choose Icon", systemImage: "photo")
        }
        if app.hasCustomIcon {
            Button {
                library.resetIcon(for: app)
            } label: {
                Label("Remove Custom Icon", systemImage: "photo.badge.arrow.down")
            }
        }

        Menu {
            ForEach(Orientation.allCases, id: \.self) { option in
                Button {
                    library.setOrientation(option, for: app)
                } label: {
                    if option == app.orientation {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            Label("Orientation", systemImage: "rotate.right")
        }

        Button {
            library.setAvoidNotch(!app.avoidNotch, for: app)
        } label: {
            if app.avoidNotch {
                Label("Use Full Screen", systemImage: "arrow.up.left.and.arrow.down.right")
            } else {
                Label("Keep Clear of Notch", systemImage: "rectangle.inset.filled")
            }
        }

        Button {
            UIPasteboard.general.string = app.launchLink
        } label: {
            Label("Copy Launch Link", systemImage: "link")
        }

        Divider()

        Button(role: .destructive) {
            deleteTarget = app
            showDelete = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 44, weight: .light))
                .foregroundColor(Color(white: 0.35))
            Text("No apps yet")
                .font(.title3.weight(.semibold))
                .foregroundColor(.white)
            Text("Tap + to add an HTML file, a folder, or a zip. You can also drop folders into Files › On My iPhone › Kite.")
                .font(.subheadline)
                .foregroundColor(Color(white: 0.55))
                .multilineTextAlignment(.center)
        }
        .padding(40)
        .padding(.top, 80)
    }
}

private struct AppTile: View {
    let app: WebApp

    var body: some View {
        VStack(spacing: 8) {
            AppIconView(app: app)
                .frame(width: 66, height: 66)
            Text(app.name)
                .font(.caption)
                .foregroundColor(.white)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

private struct AppIconView: View {
    let app: WebApp

    var body: some View {
        ZStack {
            if let icon = app.icon {
                Image(uiImage: icon)
                    .resizable()
                    .interpolation(icon.size.width < 128 ? .none : .high)
                    .scaledToFill()
            } else {
                LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(initials)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if app.remoteURL != nil {
                Image(systemName: "globe")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .padding(4)
                    .background(Circle().fill(Color.black.opacity(0.7)))
                    .offset(x: 4, y: 4)
            }
        }
    }

    private var initials: String {
        let words = app.name.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" })
        let letters = words.prefix(2).compactMap { $0.first }.map { String($0) }
        return letters.joined().uppercased()
    }

    /// Stable color per app, so an icon doesn't change between launches.
    private var tint: Color {
        let sum = app.id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return Color(hue: Double(sum % 360) / 360, saturation: 0.55, brightness: 0.72)
    }
}
