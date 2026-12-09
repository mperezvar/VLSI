"""I2C SoC integration, external open-drain slave plus CPU result monitor.
Cocotb 2.x. Run with IMAGE=firmware_i2c.hex. No UART serial dependency.
"""
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, FallingEdge, Timer, ValueChange, with_timeout, SimTimeoutError

EXPECTED = [
    ('START', 0x14), ('address 0x50 W ACK', 0x14),
    ('pointer ACK', 0x14), ('repeated START', 0x14),
    ('address 0x50 R ACK', 0x14), ('read ACK status', 0x14),
    ('read byte 0', 0xA5), ('read NACK status', 0x14),
    ('read byte 1', 0x3C), ('STOP', 0x04),
    ('second START', 0x14), ('absent address NACK', 0x16),
    ('final STOP', 0x04), ('FIN', 0x55),
]

class Slave:
    def __init__(self, dut, errors):
        self.dut = dut
        self.sda = dut.i2c_sda
        self.scl = dut.i2c_scl
        self.errors = errors

    def check(self, label, actual, expected):
        if actual == expected:
            self.dut._log.info('I2C BUS OK %s: %s', label, actual)
        else:
            self.errors.append(f'I2C BUS {label}: got {actual}, expected {expected}')
            self.dut._log.error('%s', self.errors[-1])

    async def start(self):
        while True:
            await FallingEdge(self.sda)
            await Timer(1, unit='ns')
            if str(self.scl.value) == '1':
                self.dut._log.info('I2C BUS START')
                break
        await FallingEdge(self.scl)
        await Timer(1, unit='ns')

    async def stop(self):
        while True:
            await RisingEdge(self.sda)
            await Timer(1, unit='ns')
            if str(self.scl.value) == '1':
                self.dut._log.info('I2C BUS STOP')
                return

    async def high_sample(self):
        await RisingEdge(self.scl)
        await Timer(1, unit='ns')
        bit = str(self.sda.value)
        if bit not in ('0', '1'):
            self.errors.append(f'Unknown SDA: {bit}')
            return 0
        return int(bit)

    async def low(self):
        await FallingEdge(self.scl)
        await Timer(1, unit='ns')

    async def receive(self, expected, ack=True):
        value = 0
        for _ in range(8):
            value = (value << 1) | await self.high_sample()
            await self.low()
        self.check('master byte', hex(value), hex(expected))
        # Only the addressed slave should acknowledge; fail if address is wrong.
        self.dut.slave_sda_low.value = int(ack and value == expected)
        observed = await self.high_sample()
        self.check('slave ACK/NACK on wire', observed, 0 if ack else 1)
        await self.low()
        self.dut.slave_sda_low.value = 0

    async def transmit(self, value, master_ack, stretch=False):
        for i in range(7, -1, -1):
            self.dut.slave_sda_low.value = int(not ((value >> i) & 1))
            if stretch and i == 7:
                # Hold SCL low longer than normal. Check the master's release
                # signal independently; the physical bus must remain low.
                self.dut.slave_scl_low.value = 1
                if str(self.dut.i2c_scl_drive_low.value) != '0':
                    await FallingEdge(self.dut.i2c_scl_drive_low)
                await Timer(30, unit='us')
                self.check('master released SCL during stretch',
                           str(self.dut.i2c_scl_drive_low.value), '0')
                self.check('SCL held low by slave', str(self.scl.value), '0')
                # Arm the rising-edge receiver before releasing the line.
                self.dut.slave_scl_low.value = 0
            observed = await self.high_sample()
            self.check(f'slave TX bit {i}', observed, (value >> i) & 1)
            await self.low()
        self.dut.slave_sda_low.value = 0
        observed = await self.high_sample()
        self.check('master ACK/NACK', observed, 0 if master_ack else 1)
        await self.low()

    async def run(self):
        await self.start()
        await self.receive(0xA0)
        await self.receive(0x12)
        await self.start()  # repeated START, no STOP in between (monitor below)
        await self.receive(0xA1)
        await self.transmit(0xA5, True, stretch=True)
        await self.transmit(0x3C, False)
        await self.stop()
        await self.start()
        await self.receive(0xA2, ack=False)
        await self.stop()

async def monitor_bus(dut, events):
    # Independent START/STOP monitor, including unexpected STOP before restart.
    previous = str(dut.i2c_sda.value)
    while True:
        await ValueChange(dut.i2c_sda)
        await Timer(1, unit='ns')
        current = str(dut.i2c_sda.value)
        if str(dut.i2c_scl.value) == '1':
            if previous == '1' and current == '0':
                events.append('START')
            elif previous == '0' and current == '1':
                events.append('STOP')
        previous = current

async def monitor_cpu(dut, errors, results):
    # Keep the existing bus observation point; distinguish CPU status/data
    # results from the independent external I2C wire verification.
    for _ in range(250_000):
        await FallingEdge(dut.clk)
        valid = str(dut.resultado_valido.value)
        if valid != '1':
            continue
        name, expected = EXPECTED[len(results)]
        raw = dut.resultado.value
        obtained = int(raw) if raw.is_resolvable else None
        results.append(obtained)
        if obtained == expected:
            dut._log.info('CPU OK %-25s = 0x%08X', name, obtained)
        else:
            errors.append(f'CPU {name}: got {raw}, expected 0x{expected:08X}')
            dut._log.error('%s', errors[-1])
        if len(results) == len(EXPECTED):
            return
    errors.append(f'CPU timeout: {len(results)}/{len(EXPECTED)} results')

@cocotb.test()
async def probar_i2c(dut):
    dut.resetn.value = 0
    dut.RXD.value = 1
    dut.slave_sda_low.value = 0
    dut.slave_scl_low.value = 0
    cocotb.start_soon(Clock(dut.clk, 40, unit='ns').start())
    for _ in range(5):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    await Timer(1, unit='ns')
    errors, results, events = [], [], []
    slave = cocotb.start_soon(Slave(dut, errors).run())
    monitor = cocotb.start_soon(monitor_bus(dut, events))
    cpu = cocotb.start_soon(monitor_cpu(dut, errors, results))
    dut.resetn.value = 1
    try:
        await with_timeout(cpu, 11, 'ms')
    except SimTimeoutError:
        errors.append('CPU global timeout')
    try:
        await with_timeout(slave, 1, 'ms')
    except SimTimeoutError:
        errors.append('I2C slave transaction timeout')
    await Timer(10, unit='us')
    expected_events = ['START', 'START', 'STOP', 'START', 'STOP']
    if events != expected_events:
        errors.append(f'START/STOP sequence: got {events}, expected {expected_events}')
    if str(dut.i2c_sda.value) != '1' or str(dut.i2c_scl.value) != '1':
        errors.append('Bus not idle at end')
    for task in (slave, monitor, cpu):
        if not task.done():
            task.cancel()
    dut._log.info('CPU results: %d/%d; START/STOP: %s; errors: %d',
                  len(results), len(EXPECTED), events, len(errors))
    for error in errors:
        dut._log.error('%s', error)
    assert not errors, '\n'.join(errors)
