import SwiftUI
import UIKit

struct SharePackage: Identifiable {
    let id = UUID()
    let directory: URL
    let items: [URL]

    private init(makeFiles: (URL) throws -> [URL]) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        directory = folder
        do { items = try makeFiles(folder) }
        catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    @MainActor
    init(trip: Trip, paper: Paper) throws {
        try self.init { folder in
            try BookExport.writeImages(trip, paper: paper, in: folder)
        }
    }

    init(data: Data, filename: String) throws {
        guard !data.isEmpty else { throw TravelIssue.save }
        try self.init { folder in
            let url = folder.appendingPathComponent(filename)
            try data.write(to: url, options: .atomic)
            return [url]
        }
    }

    init(fullBook trip: Trip) throws {
        try self.init(data: Archive(trip: trip).encoded(), filename: "FoldTrip.foldtrip")
    }
}

struct SystemShare: UIViewControllerRepresentable {
    let package: SharePackage
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: package.items, applicationActivities: nil)
        let folder = package.directory
        controller.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: folder)
        }
        return controller
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ShareView: View {
    let trip: Trip
    var previewVolume: Int? = nil
    @EnvironmentObject private var store: TripStore
    @State private var package: SharePackage?
    @State private var itinerary: SharedItinerary?
    @State private var busy = false
    private var paper: Paper { store.settings.paper }
    private enum Export { case pdf, singlePDF(Int), image, itinerary, file }

    var body: some View {
        let count = BookExport.sheetCount(trip, paper: paper)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    DeskBook(trip: trip, thumbnail: false)
                        .aspectRatio(10.0 / 7, contentMode: .fit)
                        .accessibilityHidden(true)
                    Text(trip.title).font(.title2.bold()).foregroundStyle(Palette.ink)
                        .padding(16)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .shadow(color: .black.opacity(0.16), radius: 9, y: 6)
                if count > 1 {
                    Label(fmt("内容已排成 %d 张纸，请逐张折叠。", count), systemImage: "doc.on.doc")
                        .foregroundStyle(Palette.red).font(.callout.bold())
                }
                if let volume = previewVolume {
                    if paper == .a4 && (0..<count).contains(volume) {
                        item(.singlePDF(volume), "doc.text", fmt("只导出第 %d 册 · A4 PDF", volume + 1),
                             tr("一张纸，横向单面。补印这册时不用再选页码。"))
                            .accessibilityIdentifier("shareCurrentVolume")
                    } else {
                        Label(tr("分页已变化，请返回拼版重新选册。"), systemImage: "arrow.triangle.2.circlepath")
                            .font(.callout).foregroundStyle(Palette.red)
                    }
                }
                item(.pdf, "printer.fill", count > 1 ? fmt("导出全部 %d 册 · %@ PDF", count, paper.rawValue)
                     : fmt("打印或导出 %@ PDF", paper.rawValue), tr("横向单面，按实际尺寸打印。"))
                    .accessibilityIdentifier("shareAllVolumes")
                item(.image, "photo.stack", tr("分享长图"), tr("按阅读顺序排好，朋友无需安装应用。"))
                item(.itinerary, "map.fill", tr("只分享行程"), tr("先预览所有日期和站点。可编辑，不含照片、备注或费用。"))
                    .accessibilityIdentifier("shareItinerary")
                item(.file, "book.closed.fill", tr("发送完整旅册"), tr("可编辑，含照片、备注、费用、同行人、清单、贴纸和提醒设置。"))
                    .accessibilityIdentifier("shareFullBook")
                NavigationLink { BookFold() } label: {
                    Label(tr("剪一刀，折三次"), systemImage: "scissors").font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .frame(maxWidth: 640).padding(20).frame(maxWidth: .infinity)
        }
        .disabled(busy)
        .overlay { if busy { ProgressView().padding(22).background(.thickMaterial, in: Circle()) } }
        .background { KraftBackground() }
        .navigationTitle(tr("导出与分享")).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $package) { SystemShare(package: $0) }
        .sheet(item: $itinerary) { ItineraryPreview(copy: $0) }
    }

    private func item(_ type: Export, _ symbol: String, _ title: String, _ detail: String) -> some View {
        Button { export(type) } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title2).foregroundStyle(Color.white)
                    .frame(width: 48, height: 48).background(Palette.ocean, in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(Palette.ink)
                    Text(detail).font(.footnote).foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 1)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.muted)
            }.multilineTextAlignment(.leading).paperCard()
        }.buttonStyle(.plain)
    }

    private func export(_ type: Export) {
        guard !busy, package == nil, itinerary == nil else { return }
        if case .itinerary = type {
            itinerary = SharedItinerary(trip)
            return
        }
        busy = true
        Task { @MainActor in
            defer { self.busy = false }
            await Task.yield()
            let trip = self.trip
            let paper = self.paper
            do {
                switch type {
                case .singlePDF(let volume):
                    guard paper == .a4, volume == self.previewVolume,
                          (0..<BookExport.sheetCount(trip, paper: paper)).contains(volume) else {
                        self.store.problem = tr("分页已变化，请返回拼版重新选册。")
                        return
                    }
                    let data = BookExport.pdf(trip, paper: paper, onlyVolume: volume)
                    self.package = try SharePackage(data: data, filename: String(format: "FoldTrip-A4-%03d.pdf", volume + 1))
                case .pdf:
                    self.package = try SharePackage(data: BookExport.pdf(trip, paper: paper),
                                               filename: "FoldTrip-" + paper.rawValue + ".pdf")
                case .image:
                    self.package = try SharePackage(trip: trip, paper: paper)
                case .file:
                    self.package = try SharePackage(fullBook: trip)
                case .itinerary:
                    return
                }
            } catch { self.store.problem = tr("导出失败，请检查储存空间。") }
        }
    }
}
