extends Node
const VERSION = "test"
func get_fingerprint() -> String: return "test"
func tr_text(text: String, _use_game := true) -> String: return text

# Startup fixture forwards the real intro patch to a test loader.
var splash_target: Node
func splash_wanted() -> bool: return splash_target != null and splash_target.splash_wanted()
func play_splash(intro: Node, done: Callable) -> void: splash_target.play_splash(intro, done)
