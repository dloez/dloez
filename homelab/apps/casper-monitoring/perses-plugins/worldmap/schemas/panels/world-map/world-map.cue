package model

import (
	"github.com/perses/shared/cue/common"
)

kind: "WorldMap"
spec: close({
	label?:      string
	calculation: common.#calculation
	format?:     common.#format
	color?:      =~"^#(?:[0-9a-fA-F]{3}){1,2}$"
})
