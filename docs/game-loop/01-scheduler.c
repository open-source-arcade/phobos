// 1. Cooperative kernel
// Part of docs/game-loop/ -- see README.md for the index and conventions.
// Address comments are HARDWARE addresses. Confidence tags:
//   [ROM] decoded from instructions      [MEASURED] observed live
//   [ANNOTATION] Ghidra label, unverified   [OPEN] not yet decoded
// ============================================================================

// ---------------------------------------------------------------------------
// 1. Cooperative kernel: 16 TCBs at 0xFF025C, stride 0x20. current-TCB
//    pointer 0xFF0460. [ROM]+[MEASURED]
// ---------------------------------------------------------------------------

struct TCB {              // stride 0x20, base 0xFF025C
    uint16_t state;        // +0x00  0/1/2 schedulable, >=4 busy/running (8 = dispatched)
    uint32_t saved_pc;      // +0x04  popped from TRAP's exception frame
    uint16_t saved_sr;      // +0x02
    uint32_t saved_usp;     // +0x08
    uint32_t initial_pc;    // +0x04  (fresh-start case only, aliases saved_pc)
    uint32_t initial_usp;   // +0x0C
    // ... +0x10/+0x14/+0x18/+0x1C zeroed by "kill task"
};

// 0x0011A4 -- the scanner. Round-robins the 16 TCBs every pass.  [ROM]+[MEASURED]
void scheduler_scan() {
    for (;;) {                                   // 0011A4: restart point
        scan_restart_flag = 0;
        TCB *tcb = &TCB_TABLE[0];
        for (int i = 0; i < 16; i++, tcb++) {     // dbra-counted, 0x20 stride
            mask_interrupts();
            if (scan_restart_flag) goto restart;  // another task asked for a rescan
            if (tcb->state >= 4) continue;        // busy/running, skip
            dispatch_table[tcb->state](tcb);      // 0/1/2 -> table at 0x0011EE.. [ROM]
            // dispatch_table[n] never returns here: it RTEs into the task
        }
        idle_spin();                              // 0x001520, full pass found nothing
        // falls through to restart
        restart:;
    }
}

// 0x0011EE/F2/F6 -- 3-entry table, indexed by tcb->state.  [ROM]
void TCB_Resume_Sleeping(TCB *tcb) {   // state == 0
    tcb->state = 8;                    // mark running
    push_exception_frame(tcb->saved_pc, tcb->saved_sr);
    restore_usp(tcb->saved_usp);
    return_from_exception();           // RTE
}
void TCB_Resume_Running(TCB *tcb) {    // state == 1 -- shared tail of Resume_Sleeping,
    push_exception_frame(tcb->saved_pc, tcb->saved_sr);  // skips the "mark running" store
    restore_usp(tcb->saved_usp);
    return_from_exception();
}
void TCB_Fresh_Start(TCB *tcb) {       // state == 2 -- first dispatch of a new task
    tcb->state = 8;
    push_exception_frame(tcb->initial_pc, /*sr=*/0);  // full interrupts enabled
    restore_usp(tcb->initial_usp);
    return_from_exception();
}

// 0x001416 -- userland "sleep until woken" wrapper. [ROM]
void sleep_until_woken() {             // callers: 0x001416
    save_all_registers();              // MOVEM.L D0-D7/A0-A6,-(A7)
    TRAP_3();                          // -> trap3_handler() below
    restore_all_registers();
}

// 0x001422 -- TRAP #3 tail (vector 35). [ROM]
void trap3_handler() {
    TCB *tcb = CURRENT_TCB;            // 0xFF0460
    uint16_t reason = D0_was_zero() ? 0x200 : 0x100;   // caller's D0 selects which
    tcb->state |= reason;              // OR in a wait-*reason* bit, not overwrite
    tcb->saved_usp = current_usp();
    tcb->saved_sr  = pop_sr_from_stack();
    tcb->saved_pc  = pop_pc_from_stack();
    goto scheduler_tail;               // 0x0011FA -- shared trampoline
}

// 0x00144C -- TRAP #4 tail. Same shape as TRAP #3 but its wrapper (0x001448:
// "trap #4; rts", 4 bytes) is far cheaper -- no register save.
// [MEASURED] one single task (TCB 15, 0xFF043C) uses this ~45x/tick;
// this is NOT a general per-object yield primitive. [ROM]+[MEASURED]
void trap4_handler() {
    TCB *tcb = CURRENT_TCB;
    tcb->state = 4;                    // plain value, not OR'd
    tcb->saved_usp = current_usp();
    tcb->saved_sr  = pop_sr_from_stack();
    tcb->saved_pc  = pop_pc_from_stack();
    goto scheduler_tail;
}

// 0x0013CE -- "kill task" tail, reached via TRAP #1. [ROM]  [MEASURED: 0 firings
// in every capture so far -- present in the jump table, never observed live]
void kill_task_handler() {
    TCB *tcb = CURRENT_TCB;
    tcb->field_0x10 = tcb->field_0x14 = tcb->field_0x18 = tcb->field_0x1C = 0;
    tcb->state = 0;
    goto scheduler_tail;
}

// 0x0011FA -- shared return-to-scheduler trampoline, reached by all three
// syscalls above and by nothing else (100.0% of firings accounted for,
// 11397/11397 in a 240-tick capture). [MEASURED]
void scheduler_tail() {
    restore_scanner_a7();
    restore_scanner_loop_state();      // TCB pointer + remaining dbra count
    goto scheduler_scan;               // resume the interrupted round-robin scan
}

// IRQ2 (vector 26, hw 0x000068) -- the ONLY per-frame housekeeping interrupt.
// IRQ4 is 4 instructions (raster split only). IRQ6 just runs IRQ2+IRQ4. [ROM]
void IRQ2_vblank_handler() {           // 0x00122C -> 0x00127C
    commit_scroll_and_priority_registers_to_0x8041xx();
    Get_CPS2_Inputs();                 // 0x001528, see below
    VIDEO_FRAME_COUNTER++;             // 0xFF8080
    MAINLOOP_VBLANK_FLAG = 0;          // 0xFF8084 -- "vblank has now happened"
    SPRITE_LIST_BUILT_FLAG = 0;        // 0xFF8095
    // [OPEN] what marks a specific SLEEPING task (state bit 0x100/0x200)
    // runnable is not decoded; the scan/dispatch half above IS fully decoded.
    // Strong unverified hypothesis: this handler clears the specific reason
    // bit (0x100 vs 0x200) the woken task was waiting on.
}
