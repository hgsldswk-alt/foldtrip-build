import StoreKit
import SwiftUI

extension TripStore {
    static let unlockID = "com.hgsldswk.foldtrip.unlock"

    func listenForPurchases() async {
        guard !isDemo else { return }
        for await verification in StoreKit.Transaction.updates {
            guard !Task.isCancelled else { return }
            if case .verified(let transaction) = verification, transaction.productID == Self.unlockID {
                await refreshEntitlements()
                await transaction.finish()
            }
        }
    }

    func refreshEntitlements() async {
        guard !isDemo else { return }
        var unlocked = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Self.unlockID,
               transaction.productType == .nonConsumable, transaction.revocationDate == nil {
                unlocked = true
            }
        }
        if unlocked != hasPro { setPro(unlocked) }
    }

    func loadPrice() async {
        guard !isDemo, product == nil else { return }
        do {
            product = try await Product.products(for: [Self.unlockID]).first { $0.type == .nonConsumable }
        } catch { product = nil }
        if product == nil { purchaseMessage = tr("暂时无法读取价格，请稍后重试。") }
    }

    func purchase(restore: Bool) async {
        guard !purchasing && !isDemo else { return }
        purchasing = true
        purchaseMessage = nil
        defer { purchasing = false }
        do {
            if restore {
                try await AppStore.sync()
                await refreshEntitlements()
                purchaseMessage = hasPro ? tr("购买已恢复") : tr("没有找到可恢复的购买。")
                return
            }
            await loadPrice()
            guard let product else { return }
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                guard transaction.productID == Self.unlockID, transaction.revocationDate == nil else {
                    purchaseMessage = tr("购买验证失败，请稍后恢复购买。")
                    return
                }
                setPro(true)
                await transaction.finish()
            case .success(.unverified(_, _)):
                purchaseMessage = tr("购买验证失败，请稍后恢复购买。")
            case .pending:
                purchaseMessage = tr("正在等待购买批准。")
            case .userCancelled: break
            @unknown default: purchaseMessage = tr("请稍后再试。")
            }
        } catch { purchaseMessage = tr("无法完成购买或恢复，请稍后重试。") }
    }
}

struct PaywallView: View {
    @EnvironmentObject private var store: TripStore
    @Environment(\.dismiss) private var dismiss

    private var price: String {
        if store.isDemo { return "US$3.99" }
        return store.product?.displayPrice ?? tr("查看价格")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 0) {
                        ArtImage("OpenBook", fill: true)
                            .aspectRatio(1.8, contentMode: .fit).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 11) {
                            Text(tr("把每次旅行都装订成册"))
                                .font(.title.bold()).padding(.bottom, 4)
                            benefit(.notebook, tr("不限旅册数量"))
                            benefit(.instant, tr("全部版式、贴纸和照片回忆页"))
                            benefit(.train, tr("桌面和锁屏的四种小组件"))
                            benefit(.ramen, tr("多人分账与结清表"))
                        }
                        .padding(18)
                    }
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .shadow(color: .black.opacity(0.16), radius: 9, y: 6)
                    Text(tr("免费版含两本旅册、两套版式、持物清单、长图、折页 PDF 和备份恢复。"))
                        .font(.footnote).foregroundStyle(Palette.ink)
                    Button {
                        Task { await store.purchase(restore: false) }
                    } label: {
                        Text(fmt("一次买断 · %@", price)).font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                    }
                    .buttonStyle(TicketButton(fill: store.accent))
                    .accessibilityIdentifier("unlock")
                    .disabled(store.purchasing)
                    Text(tr("永久使用，无订阅")).font(.footnote).foregroundStyle(Palette.ink)
                    Button(tr("恢复购买")) { Task { await store.purchase(restore: true) } }
                        .font(.headline).foregroundStyle(Palette.blue)
                        .disabled(store.purchasing)
                    if store.purchasing { ProgressView() }
                    if let message = store.purchaseMessage { Text(message).font(.footnote) }
                }
                .frame(maxWidth: 520).padding(20).frame(maxWidth: .infinity)
            }
            .background { KraftBackground() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").font(.title2)
                            .foregroundStyle(Palette.muted)
                    }.accessibilityLabel(tr("关闭")).accessibilityIdentifier("closePaywall")
                }
            }
        }
        .tint(store.accent)
        .onChange(of: store.hasPro) { _, unlocked in if unlocked { dismiss() } }
        .task {
            store.purchaseMessage = nil
            await store.loadPrice()
        }
    }

    private func benefit(_ kind: StickerKind, _ text: String) -> some View {
        HStack(spacing: 12) {
            StickerArt(kind: kind).frame(width: 32, height: 32).accessibilityHidden(true)
            Text(text).font(.body.weight(.medium))
        }
    }
}
