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

Fill Source Buffer
    Execute Command           sysbus WriteDoubleWord ${SRC} 0x11111111
    Execute Command           sysbus WriteDoubleWord 0x20000004 0x22222222
    Execute Command           sysbus WriteDoubleWord 0x20000008 0x33333333
    Execute Command           sysbus WriteDoubleWord 0x2000000C 0x44444444

Clear Destination Buffer
    Execute Command           sysbus WriteDoubleWord ${DST} 0x00000000
    Execute Command           sysbus WriteDoubleWord 0x20010004 0x00000000
    Execute Command           sysbus WriteDoubleWord 0x20010008 0x00000000
    Execute Command           sysbus WriteDoubleWord 0x2001000C 0x00000000

Configure Memory To Peripheral Channel
    # Transfer 4 data units (32-bit each) from SRC to DST.
    Execute Command           sysbus WriteDoubleWord ${DMA_CMAR1} ${SRC}
    Execute Command           sysbus WriteDoubleWord ${DMA_CPAR1} ${DST}
    Execute Command           sysbus WriteDoubleWord ${DMA_CNDTR1} 0x4
    Execute Command           sysbus WriteDoubleWord ${DMA_CCR1} ${CCR_CONFIG}

Enable Channel
    Execute Command           sysbus WriteDoubleWord ${DMA_CCR1} ${CCR_ENABLE}

Request Transfer On Channel 1
    # Simulate a peripheral DMA request on channel 1.
    Execute Command           dma OnGPIO 1 true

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

Should Transfer All Data Units Memory To Peripheral
    [Documentation]    A 4-unit, 32-bit memory-to-peripheral transfer driven by
    ...                peripheral requests must copy all four words. The stock model
    ...                treats CNDTR as a byte count and completes the whole channel on
    ...                the first mis-sized transfer, so only the first word is copied
    ...                and this test fails on unfixed Renode.
    Load Machine
    Fill Source Buffer
    Clear Destination Buffer
    Configure Memory To Peripheral Channel
    Enable Channel

    # Four peripheral requests should move four data units.
    Request Transfer On Channel 1
    Request Transfer On Channel 1
    Request Transfer On Channel 1
    Request Transfer On Channel 1

    ${w0}=    Execute Command    sysbus ReadDoubleWord ${DST}
    ${w1}=    Execute Command    sysbus ReadDoubleWord 0x20010004
    ${w2}=    Execute Command    sysbus ReadDoubleWord 0x20010008
    ${w3}=    Execute Command    sysbus ReadDoubleWord 0x2001000C
    Should Contain            ${w0}    0x11111111
    Should Contain            ${w1}    0x22222222
    Should Contain            ${w2}    0x33333333
    Should Contain            ${w3}    0x44444444
