package model

import (
	"github.com/perses/shared/cue/common"
)

kind: "WorldMap"
spec: close({
	label?:        string
	calculation:   common.#calculation
	format?:       common.#format
	mode?:         "value" | "refused-share"
	color?:        =~"^#(?:[0-9a-fA-F]{3}){1,2}$"
	refusedColor?: =~"^#(?:[0-9a-fA-F]{3}){1,2}$"
})
