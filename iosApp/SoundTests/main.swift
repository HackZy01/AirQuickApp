import Foundation

var sounds = SoundEvents()
let consent = #"{"type":"transfer","id":"1","direction":"incoming","state":"consent"}"#
let incomingDone = #"{"type":"transfer","id":"1","direction":"incoming","state":"finished"}"#
let outgoingDone = #"{"type":"transfer","id":"1","direction":"outgoing","state":"finished"}"#
let failed = #"{"type":"transfer","id":"2","direction":"outgoing","state":"failed"}"#
assert(sounds.sound(for: consent) == "receive_consent")
assert(sounds.sound(for: consent) == nil)
assert(sounds.sound(for: incomingDone) == "receive_success")
assert(sounds.sound(for: incomingDone) == nil)
assert(sounds.sound(for: outgoingDone) == "send_success")
assert(sounds.sound(for: failed) == "failure")
assert(sounds.sound(for: #"{"type":"error"}"#) == "failure")
assert(sounds.sound(for: "invalid") == nil)
print("SoundEvents tests passed")
