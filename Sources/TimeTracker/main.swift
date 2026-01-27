//
//  main.swift
//  TimeTracker
//
//  Entry point for the application.
//  Sets up NSApplication with our AppDelegate.
//

import Cocoa

// Create the application instance
let app = NSApplication.shared

// Set activation policy to accessory (menu bar only, no dock icon)
app.setActivationPolicy(.accessory)

// Create and set the delegate
let delegate = AppDelegate()
app.delegate = delegate

// Run the application
app.run()
