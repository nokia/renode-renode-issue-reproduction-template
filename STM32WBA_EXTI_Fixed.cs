//
// Copyright (c) 2010-2026 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//
// This is the upstream STM32WBA_EXTI model together with its STM32_EXTICore
// helper, with the classes renamed to STM32WBA_EXTI_Fixed and
// STM32_EXTICore_Fixed so they can be compiled at runtime alongside the
// built-in Antmicro.Renode.Peripherals.IRQControllers.STM32WBA_EXTI.
//
// Two functional changes correct the signal edge routing:
//
//   * STM32WBA_EXTI_Fixed.UpdateGPIO passes the level the line settled at
//     rather than a literal true, so the two edge directions are
//     distinguishable at all, and
//   * STM32_EXTICore_Fixed.UpdatePendingValue picks the pending register from
//     that level and always sets the flag, rather than writing the level as
//     the flag value.
//
// Upstream selects the register with an inverted comparison on an argument
// that is always true, so every edge is reported in EXTI_FPR1 and EXTI_RPR1 is
// never set.
//
using System.Collections.Generic;
using System.Collections.ObjectModel;

using Antmicro.Renode.Core;
using Antmicro.Renode.Core.Structure.Registers;
using Antmicro.Renode.Logging;
using Antmicro.Renode.Utilities;

namespace Antmicro.Renode.Peripherals.IRQControllers
{
    public class STM32_EXTICore_Fixed
    {
        public STM32_EXTICore_Fixed(IPeripheral parent, ulong lineConfigurableMask, bool treatOutOfRangeLinesAsDirect = false,
                              bool separateConfigs = false, bool allowMaskingDirectLines = true)
        {
            this.parent = parent;
            this.treatOutOfRangeLinesAsDirect = treatOutOfRangeLinesAsDirect;
            this.allowMaskingDirectLines = allowMaskingDirectLines;
            this.separateConfigs = separateConfigs;
            LineConfigurableMask = lineConfigurableMask;
        }

        public bool CanSetInterruptValue(byte lineNumber, bool value, out bool isLineConfigurable)
        {
            // Line out of range will never be reported as configurable
            isLineConfigurable = IsLineConfigurable(lineNumber, out var isOutOfRange);
            if(isOutOfRange)
            {
                return treatOutOfRangeLinesAsDirect;
            }

            // When using separeteConfigs the 'InterruptMask' is not used
            if(!separateConfigs && !BitHelper.IsBitSet(InterruptMask.Value, lineNumber))
            {
                if(isLineConfigurable || allowMaskingDirectLines)
                {
                    return false;
                }
            }

            if(isLineConfigurable)
            {
                var raisingEvent = (BitHelper.IsBitSet(RisingEdgeMask.Value, lineNumber) && value);
                var fallingEvent = (BitHelper.IsBitSet(FallingEdgeMask.Value, lineNumber) && !value);

                return raisingEvent || fallingEvent;
            }

            return true;
        }

        public bool IsLineConfigurable(byte lineNumber, out bool isOutOfRange)
        {
            if(lineNumber >= MaxLineNumber)
            {
                if(!treatOutOfRangeLinesAsDirect)
                {
                    parent.Log(LogLevel.Error, "Invalid line number: {0}. Accepted range is [0;{1})", lineNumber, MaxLineNumber);
                }
                isOutOfRange = true;
                return false;
            }
            isOutOfRange = false;
            return BitHelper.IsBitSet(LineConfigurableMask, lineNumber);
        }

        public void UpdatePendingValue(byte bit, bool value)
        {
            IValueRegisterField registerField;
            var pending = value;
            if(separateConfigs)
            {
                // 'value' is the level the line settled at, so it selects the
                // register, while the pending flag itself is always set.
                registerField = value ? PendingRaisingInterrupts : PendingFallingInterrupts;
                pending = true;
            }
            else
            {
                registerField = PendingInterrupts;
            }
            var reg = registerField.Value;
            BitHelper.SetBit(ref reg, (byte)bit, pending);
            registerField.Value = reg;
        }

        public ulong LineConfigurableMask { get; }

        // Those fields have to be public, as they should be used as out parameters
        // You could use ref properties instead, but mono may generate bad IL for them

        public IValueRegisterField InterruptMask;
        public IValueRegisterField PendingInterrupts;
        public IValueRegisterField RisingEdgeMask;
        public IValueRegisterField FallingEdgeMask;
        // Below fields are used only when the 'separateConfigs' is set
        public IValueRegisterField PendingRaisingInterrupts;
        public IValueRegisterField PendingFallingInterrupts;

        private readonly IPeripheral parent;

        private readonly bool treatOutOfRangeLinesAsDirect;
        private readonly bool allowMaskingDirectLines;
        private readonly bool separateConfigs;

        // Max number is 64 due to using ulongs as backing values
        private const byte MaxLineNumber = 64;
    }

    public class STM32WBA_EXTI_Fixed : BasicDoubleWordPeripheral, IKnownSize, ILocalGPIOReceiver, INumberedGPIOOutput
    {
        public STM32WBA_EXTI_Fixed(IMachine machine, int numberOfOutputLines) : base(machine)
        {
            this.numberOfLines = numberOfOutputLines;
            core = new STM32_EXTICore_Fixed(this, lineConfigurableMask: 0x1FFFF, separateConfigs: true);
            var innerConnections = new Dictionary<int, IGPIO>();
            for(var i = 0; i < numberOfOutputLines; ++i)
            {
                innerConnections[i] = new GPIO();
            }
            Connections = new ReadOnlyDictionary<int, IGPIO>(innerConnections);
            internalReceiversCache = new Dictionary<int, InternalReceiver>();
            DefineRegisters();
        }

        public IGPIOReceiver GetLocalReceiver(int index)
        {
            if(!internalReceiversCache.TryGetValue(index, out var receiver))
            {
                receiver = new InternalReceiver(this, index);
                internalReceiversCache.Add(index, receiver);
            }
            return receiver;
        }

        public override void Reset()
        {
            base.Reset();
            foreach(var connection in Connections.Values)
            {
                connection.Unset();
            }
            foreach(var receiver in internalReceiversCache.Values)
            {
                for(int pin = 0; pin < GpioPins; ++pin)
                {
                    receiver.UpdateGPIO(pin);
                }
            }
        }

        public long Size => 0x1000;

        public IReadOnlyDictionary<int, IGPIO> Connections { get; }

        private void DefineRegisters()
        {
            RegistersCollection.DefineRegister((long)Registers.RaisingTriggerSelection)
                .WithValueField(0, 17, out core.RisingEdgeMask, name: "RT")
                .WithReservedBits(17, 15);

            RegistersCollection.DefineRegister((long)Registers.FallingTriggerSelection)
                .WithValueField(0, 17, out core.FallingEdgeMask, name: "FT")
                .WithReservedBits(17, 15);

            RegistersCollection.DefineRegister((long)Registers.SoftwareInterruptEvent)
                .WithValueField(0, 32, name: "SWIER", changeCallback: (_, value) =>
                {
                    BitHelper.ForeachActiveBit(value & core.InterruptMask.Value, bit =>
                    {
                        Connections[bit].Set();
                    });
                });

            RegistersCollection.DefineRegister((long)Registers.RaisingTriggerPending)
                .WithValueField(0, numberOfLines, out core.PendingRaisingInterrupts,
                    writeCallback: (_, val) => BitHelper.ForeachActiveBit(val, x => Connections[x].Unset()), name: "RPIF");

            RegistersCollection.DefineRegister((long)Registers.FallingTriggerPending)
                .WithValueField(0, numberOfLines, out core.PendingFallingInterrupts,
                    writeCallback: (_, val) => BitHelper.ForeachActiveBit(val, x => Connections[x].Unset()), name: "FPIF");

            RegistersCollection.DefineRegister((long)Registers.SecurityConfiguration);

            RegistersCollection.DefineRegister((long)Registers.PrivilegeConfiguration);

            for(var registerIndex = 0; registerIndex < InterruptSelectionRegistersCount; registerIndex++)
            {
                var reg = new DoubleWordRegister(this, 0);
                for(var fieldNumber = 0; fieldNumber < NumberOfPortsPerInterruptSelectionRegister; ++fieldNumber)
                {
                    var pinNumber = registerIndex * 4 + fieldNumber;
                    extiMappings[pinNumber] = reg.DefineValueField(8 * fieldNumber, 8, name: $"EXTI{pinNumber}",
                        changeCallback: (_, portNumber) =>
                        {
                            Connections[pinNumber].Unset();
                            ((InternalReceiver)GetLocalReceiver((int)portNumber)).UpdateGPIO(pinNumber);
                        }
                    );
                }
                RegistersCollection.AddRegister((long)Registers.ExternalInterruptSelection1 + 4 * registerIndex, reg);
            }

            RegistersCollection.DefineRegister((long)Registers.Lock);

            RegistersCollection.DefineRegister((long)Registers.WakeUpInterruptMask);

            RegistersCollection.DefineRegister((long)Registers.WakeUpEventMask);
        }

        private readonly STM32_EXTICore_Fixed core;
        private readonly int numberOfLines;
        private readonly Dictionary<int, InternalReceiver> internalReceiversCache;
        private readonly IValueRegisterField[] extiMappings = new IValueRegisterField[GpioPins];

        private const uint InterruptSelectionRegistersCount = 4;
        private const int GpioPins = 16;
        private const int NumberOfPortsPerInterruptSelectionRegister = GpioPins / (int)InterruptSelectionRegistersCount;

        private class InternalReceiver : IGPIOReceiver
        {
            public InternalReceiver(STM32WBA_EXTI_Fixed parent, int portNumber)
            {
                this.parent = parent;
                this.portNumber = portNumber;
                this.state = new bool[GpioPins];
            }

            public void OnGPIO(int pinNumber, bool value)
            {
                if(pinNumber >= GpioPins)
                {
                    parent.Log(LogLevel.Error, "GPIO port {0}, pin {1}, is not supported. Up to {2} pins are supported", portNumber, pinNumber, GpioPins);
                    return;
                }
                parent.Log(LogLevel.Noisy, "GPIO port {0}, pin {1}, raised IRQ: {2}", portNumber, pinNumber, value);
                state[pinNumber] = value;

                UpdateGPIO(pinNumber);
            }

            public void UpdateGPIO(int pinNumber)
            {
                if((int)parent.extiMappings[pinNumber].Value == portNumber)
                {
                    var value = state[pinNumber];
                    if(parent.core.CanSetInterruptValue((byte)pinNumber, value, out var _))
                    {
                        parent.core.UpdatePendingValue((byte)pinNumber, value);
                        parent.Connections[pinNumber].Set(true);
                    }
                }
            }

            public void Reset()
            {
                // IRQs are cleared on Parent reset
                // Don't clear `state` array here - as it represents the state of input signals, and is not a property of this peripheral
                // The state can only be cleared when the input signal is reset - but it's not controlled by us, but by the peripheral connected to OnGPIO (IRQ/GPIO line)
                // and since peripherals with connected GPIOs will naturally unset them in their Reset, the state array won't contain stale data
            }

            // The state is recorded, so it's possible to update the GPIO state when changing source peripheral
            // since this peripheral is effectively a mux - when changing input source, it's needed to get the other source's value
            private readonly bool[] state;
            private readonly STM32WBA_EXTI_Fixed parent;
            private readonly int portNumber;
        }

        private enum Registers
        {
            RaisingTriggerSelection     = 0x0,  // EXTI_RTSR1
            FallingTriggerSelection     = 0x4,  // EXTI_FTSR1
            SoftwareInterruptEvent      = 0x8,  // EXTI_SWIER1
            RaisingTriggerPending       = 0xc,  // EXTI_RPR1
            FallingTriggerPending       = 0x10, // EXTI_FPR1
            SecurityConfiguration       = 0x14, // EXTI_SECCFGR1
            PrivilegeConfiguration      = 0x18, // EXTI_PRIVCFGR1
            ExternalInterruptSelection1 = 0x60, // EXTI_EXTICR1
            ExternalInterruptSelection2 = 0x64, // EXTI_EXTICR2
            ExternalInterruptSelection3 = 0x68, // EXTI_EXTICR3
            ExternalInterruptSelection4 = 0x6c, // EXTI_EXTICR4
            Lock                        = 0x70, // EXTI_LOCKR
            WakeUpInterruptMask         = 0x80, // EXTI_IMR1
            WakeUpEventMask             = 0x84, // EXTI_EMR1
        }
    }
}
