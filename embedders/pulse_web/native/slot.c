#include <stdint.h>

// Process-wide handle for the Blood HostSnap box. Blood 0.0.24 has no mutable
// module globals, and pulse_widgets.CounterApp is not Storable (it holds `fn`
// builders), so the Wasm/C ABI singleton is a generation-tagged hot-box handle
// stored here. Native tests and a future wasm host share this slot.
// Temporary bridge: T-029 replaces this file once Blood supports mutable
// module globals or opaque ABI handles. Boundary: pulse_web_slot_load /
// pulse_web_slot_store only; widget, raster, and semantics stay in Blood.
static uint64_t pulse_web_host_slot = 0;

uint64_t pulse_web_slot_load(void) {
    return pulse_web_host_slot;
}

void pulse_web_slot_store(uint64_t value) {
    pulse_web_host_slot = value;
}
