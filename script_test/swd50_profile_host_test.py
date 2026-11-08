"""Exercise the EVKLite 300 MHz profile with an independent fake timer."""
import os
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1] / 'firmware/application_5301/src/dap'
swd = (root / 'SW_DP/SW_DP.c').read_text(encoding='utf-8')
dap = (root / 'DAP.c').read_text(encoding='utf-8')
swd_start = swd.index('/* The prebuilt fixed-rate engines')
swd_end = swd.index('void SWD_DynamicLoad_Slow(void)', swd_start)
dap_start = dap.index('static uint8_t Set_Clock_Delay(')
dap_end = dap.index('// Get DAP Information', dap_start)

source = r'''
#include <assert.h>
#include "SW_DP.h"

#define DAP_PORT_SWD 1U
#define DAP_PORT_JTAG 2U
static struct { uint32_t debug_port, clock_delay; } DAP_Data;
static uint32_t swd_nominal_hz;

#ifdef SLPRO_EXPERIMENTAL_SWD50
#define BOARD_PIN_JTMS 0
#define BOARD_PIN_JTCK 1
#define IOC_PAD_PAD_CTL_HYS_MASK 0x80U
#define IOC_PAD_PAD_CTL_SPD_MASK 0x300U
#define IOC_PAD_PAD_CTL_SPD_SET(v) ((v) << 8)
static struct { struct { uint32_t PAD_CTL; } PAD[2]; } ioc;
#define HPM_IOC (&ioc)

static uint32_t clock_ticks = UINT32_MAX - 100U;
static uint32_t cycles = UINT32_MAX - 100U;
static uint32_t cpu_hz = 300000000U, ahb_hz = 100000000U, elapsed_cycles = 300U;
static unsigned timer_stopped;
#define HPM_MCHTMR (&clock_ticks)
enum { clock_cpu0, clock_ahb };

static uint64_t mchtmr_get_count(uint32_t *timer)
{
    clock_ticks += timer_stopped ? 0U : 24U;
    return *timer;
}

static uint64_t hpm_csr_get_core_cycle(void)
{
    cycles += elapsed_cycles;
    return cycles;
}

static uint32_t clock_get_frequency(unsigned clock)
{
    return clock == clock_cpu0 ? cpu_hz : ahb_hz;
}

static void (*seq_func)(uint32_t, const uint8_t *, uint32_t);
static uint8_t (*write_func)(uint32_t, uint32_t *, uint32_t);
static uint8_t (*read_func)(uint32_t, uint32_t *, uint32_t);
uint8_t swd_fast50_read(uint32_t header, uint32_t *data, uint32_t delay)
{
    return (uint8_t)(header + *data + delay);
}
void swd_fast60_seq(uint32_t count, const uint8_t *data, uint32_t delay)
{
    (void)count;
    (void)data;
    (void)delay;
}
uint8_t swd_fast60_read(uint32_t header, uint32_t *data, uint32_t delay)
{
    return (uint8_t)(header + *data + delay);
}
uint8_t swd_fast60_write(uint32_t header, uint32_t *data, uint32_t delay)
{
    return (uint8_t)(header + *data + delay);
}
#endif
''' + swd[swd_start:swd_end] + r'''
void SWD_DynamicLoad_Slow(void) { swd_nominal_hz = 0U; }
void SWD_DynamicLoad_20M(void) { swd_nominal_hz = SWD_LEGACY_RATE(20000000U); }
void SWD_DynamicLoad_30M(void) { swd_nominal_hz = SWD_LEGACY_RATE(30000000U); }
void SWD_DynamicLoad_36M(void) { swd_nominal_hz = SWD_LEGACY_RATE(36000000U); }
void SWD_DynamicLoad_45M(void) { swd_nominal_hz = SWD_LEGACY_RATE(45000000U); }
void SWD_DynamicLoad_60M(void)
{
    swd_nominal_hz = SWD_LEGACY_RATE(60000000U);
#ifdef SLPRO_EXPERIMENTAL_SWD50
    seq_func = 0;
    write_func = 0;
    read_func = 0;
#endif
}
uint32_t swd_speed_calc(uint32_t hz) { assert(hz == 1000000U); return 1500U; }
''' + dap[dap_start:dap_end] + r'''
int main(void)
{
    DAP_Data.debug_port = DAP_PORT_SWD;
    assert(Set_Clock_Delay(45000000U) && swd_nominal_hz == SWD_LEGACY_RATE(45000000U));
#ifdef SLPRO_EXPERIMENTAL_SWD50
    const uint32_t original_pad = 0x10U;
    const uint32_t original_clock_pad = 0x320U;
    ioc.PAD[0].PAD_CTL = original_pad;
    ioc.PAD[1].PAD_CTL = original_clock_pad;
    cpu_hz = 360000000U;
    assert(!Set_Clock_Delay(50000000U) && swd_nominal_hz == 37500000U);
    cpu_hz = 300000000U;
    ahb_hz = 0U;
    assert(!Set_Clock_Delay(60000000U) && swd_nominal_hz == 37500000U);
    ahb_hz = 100000000U;
    elapsed_cycles = 12U;
    assert(!Set_Clock_Delay(50000000U) && swd_nominal_hz == 37500000U);
    elapsed_cycles = 300U;
    timer_stopped = 1U;
    assert(!Set_Clock_Delay(60000000U) && swd_nominal_hz == 37500000U);
    timer_stopped = 0U;
    assert(ioc.PAD[0].PAD_CTL == original_pad);
    assert(Set_Clock_Delay(50000000U) && swd_nominal_hz == 50000000U && read_func == swd_fast50_read);
    assert(ioc.PAD[0].PAD_CTL == (original_pad | IOC_PAD_PAD_CTL_HYS_MASK));
    assert(ioc.PAD[1].PAD_CTL == 0x120U);
    elapsed_cycles = 12U;
    assert(!Set_Clock_Delay(60000000U) && swd_nominal_hz == 50000000U && read_func == swd_fast50_read);
    assert(ioc.PAD[0].PAD_CTL == (original_pad | IOC_PAD_PAD_CTL_HYS_MASK));
    assert(ioc.PAD[1].PAD_CTL == 0x120U);
    elapsed_cycles = 300U;
    assert(Set_Clock_Delay(60000000U) && swd_nominal_hz == 60000000U && read_func == swd_fast60_read);
    assert(seq_func == swd_fast60_seq && write_func == swd_fast60_write && ioc.PAD[0].PAD_CTL == original_pad);
    assert(ioc.PAD[1].PAD_CTL == original_clock_pad);
    assert(Set_Clock_Delay(50000000U) && read_func == swd_fast50_read);
    DAP_Data.debug_port = DAP_PORT_JTAG;
    assert(Set_Clock_Delay(50000000U) && swd_nominal_hz == 37500000U);
    assert(ioc.PAD[0].PAD_CTL == original_pad);
    assert(ioc.PAD[1].PAD_CTL == original_clock_pad);
#else
    assert(Set_Clock_Delay(50000000U) && swd_nominal_hz == 45000000U);
    assert(Set_Clock_Delay(60000000U) && swd_nominal_hz == 60000000U);
#endif
    assert(Set_Clock_Delay(1000000U) && swd_nominal_hz == 0U);
    assert(swd_request_header(0xFU) == 0x9FU);
    assert(swd_request_header(0x2U) == 0xA5U);
    return 0;
}
'''

with tempfile.TemporaryDirectory(prefix='swd50-host-') as directory:
    scratch = Path(directory)
    unit = scratch / 'test.c'
    unit.write_text(source, encoding='utf-8')
    for flags in ([], ['-DSLPRO_EXPERIMENTAL_SWD50=1']):
        output = scratch / ('test.exe' if os.name == 'nt' else 'test')
        subprocess.run([os.environ.get('CC', 'gcc'), '-std=c11', '-Wall', '-Wextra', '-Werror',
                        f'-I{root / "SW_DP"}', *flags, str(unit), '-o', str(output)],
                       check=True)
        subprocess.run([str(output)], check=True)
print('SWD profiles: default rates, 300 MHz qualification, 50/60 MHz switching and pad restore PASS')
