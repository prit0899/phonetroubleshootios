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
            // Supports both Light and Dark Mode so low-vision users can pick the
            // higher-contrast option that works for them.
            RootTabView()
        }
    }
}
