//
//  DictionaryProfilePickerRow.swift
//  Aidoku
//
//  Created by Hermes on 12/9/26.
//

import SwiftUI

/// The active profile as a menu row, shared by every screen that hosts dictionary settings so the
/// profile can be switched where the user already is.
@available(iOS 18.0, *)
struct DictionaryProfilePickerRow: View {
    @State private var store = DictionaryProfileStore.shared

    var body: some View {
        Picker(NSLocalizedString("PROFILE"), selection: Binding(
            get: { store.activeID },
            set: { store.setActive(id: $0) }
        )) {
            ForEach(store.profiles) { profile in
                Text(profile.name)
                    .tag(profile.id)
            }
        }
    }
}
