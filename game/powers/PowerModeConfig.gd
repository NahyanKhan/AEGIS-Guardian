extends RefCounted

const COMPONENTS: Array[String] = ["cpu", "gpu", "npu"]
const COLORS := {"none": Color("00C7FD"), "cpu": Color("00C7FD"),
	"gpu": Color("7C5CFF"), "npu": Color("FF3B9A")}
const ACCENTS := {"none": Color("00C7FD"), "cpu": Color("00C7FD"),
	"gpu": Color("00E5FF"), "npu": Color("FFD166")}
const CPU_COST := 12.0
const HEAVY_MULT := 1.4
const FINISHER_MULT := 1.5
const GPU_COST := 60.0
const BASE_COST := 50.0
const GPU_RADIUS := 6.0
const NPU_DRAIN := 2.0
const OVERDRIVE_SECONDS := 8.0
const CRITICAL_HP := 0.25
