//
//  phoneTroubleshootApp.swift
//  phoneTroubleshoot
//
//  Created by prit on 14/05/26.
//

import SwiftUI

@main
struct phoneTroubleshootApp: App {
    var body: some Scene {
        WindowGroup {
            TroubleshootFlowView()
                .preferredColorScheme(.light) // Better visibility for 50+ users
        }
    }
}
