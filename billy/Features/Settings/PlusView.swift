//
//  PlusView.swift
//  billy
//

import StoreKit
import SwiftUI

/// The sheet that sells Billy Plus: a short explanation and the native `StoreView` with the two ways to get it
/// (the monthly "Supportami" and the one-time purchase). The store view loads the products, shows the prices
/// in the user's currency and runs the purchase: the app only reacts to the result.
struct PlusView: View {
    @Environment(PurchaseObserver.self) private var purchases
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Billy Plus")
                        .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                    Text("Sincronizzi i tuoi dati tra i tuoi dispositivi con iCloud e, più avanti, condividi un conto con un'altra persona. Tutto il resto di Billy resta gratis, copia di sicurezza compresa.")
                        .foregroundStyle(Palette.muted)
                }
                .padding(.horizontal)

                StoreView(ids: PlusProducts.all)
                    .storeButton(.hidden, for: .cancellation)
                    .storeButton(.visible, for: .restorePurchases)
                    // The result of a purchase made right here. Purchases that happen elsewhere (offer codes,
                    // another device) come through `Transaction.updates` instead.
                    .onInAppPurchaseCompletion { _, result in
                        if case .success(.success(let verification)) = result {
                            await purchases.handle(verification)
                        }
                    }
            }
            .screenBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 540)
        #endif
    }
}

#if DEBUG

#Preview("Billy Plus") {
    let store = EntitlementStore()
    return PlusView()
        .environment(PurchaseObserver(entitlements: store))
        .previewScreen()
}

#endif
