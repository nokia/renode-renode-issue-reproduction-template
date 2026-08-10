*** Variables ***
${SCRIPT}                     ${CURDIR}/test.resc

# STM32G0 DMA channel 1 registers (DMA base 0x40020000)
${DMA_CCR1}                   0x40020008
${DMA_CNDTR1}                 0x4002000C
${DMA_CPAR1}                  0x40020010
${DMA_CMAR1}                  0x40020014

# Memory regions declared in stm32g0_dma.repl
${SRC}                        0x20000000
${DST}                        0x20010000

# Channel configuration: DIR=1 (memory-to-peripheral), PINC=1, MINC=1,
# PSIZE=32-bit, MSIZE=32-bit. Bit 0 is the channel enable (EN) bit.
${CCR_CONFIG}                 0x00000AD0
${CCR_ENABLE}                 0x00000AD1

*** Keywords ***
Load Machine
    Execute Script            ${SCRIPT}

Configure Memory To Peripheral Channel
    # Transfer 4 data units (32-bit each) from SRC to DST.
    Execute Command           sysbus WriteDoubleWord ${DMA_CMAR1} ${SRC}
    Execute Command           sysbus WriteDoubleWord ${DMA_CPAR1} ${DST}
    Execute Command           sysbus WriteDoubleWord ${DMA_CNDTR1} 0x4
    Execute Command           sysbus WriteDoubleWord ${DMA_CCR1} ${CCR_CONFIG}

Enable Channel
    Execute Command           sysbus WriteDoubleWord ${DMA_CCR1} ${CCR_ENABLE}

*** Test Cases ***
Should Read Back Channel Enable Bit
    [Documentation]    Writing EN=1 to the channel configuration register must be
    ...                observable on read-back. The stock model hard-codes the EN
    ...                bit to read as 0 (valueProviderCallback: _ => false), so this
    ...                assertion fails on unfixed Renode.
    Load Machine
    Configure Memory To Peripheral Channel
    Enable Channel

    ${ccr}=    Execute Command    sysbus ReadDoubleWord ${DMA_CCR1}
    Should Contain            ${ccr}    0x00000AD1    ignore_case=True
