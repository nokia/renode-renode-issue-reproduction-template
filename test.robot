*** Variables ***
${SCRIPT}                     ${CURDIR}/test.resc

# STM32G0 ADC registers (ADC base 0x40012400)
${ADC_ISR}                    0x40012400
${ADC_CR}                     0x40012408
${ADC_CFGR1}                  0x4001240C
${ADC_CHSELR}                 0x40012428

${CR_ADEN}                    0x00000001
${CR_ADEN_ADSTART}            0x00000005
${CFGR1_CHSELRMOD}            0x00200000
${ISR_EOC}                    0x00000004

# A sequence holding a single entry: SQ1 selects channel 1 and SQ2 holds the
# 0xF marker which ends the sequence. The remaining entries are left at 0xF too,
# which is what software does when it programs a shorter sequence.
${SEQUENCE_OF_CHANNEL_1}      0xFFFFFFF1

*** Keywords ***
Load Machine
    Execute Script            ${SCRIPT}

Enable ADC
    Execute Command           sysbus WriteDoubleWord ${ADC_CR} ${CR_ADEN}

Select Channel Sequencer
    # CFGR1.CHSELRMOD switches CHSELR from a channel bitmask to a sequence of
    # eight 4-bit entries, each naming the channel to convert.
    Execute Command           sysbus WriteDoubleWord ${ADC_CFGR1} ${CFGR1_CHSELRMOD}

Program Sequence Of Channel 1
    Execute Command           sysbus WriteDoubleWord ${ADC_CHSELR} ${SEQUENCE_OF_CHANNEL_1}

Start Conversion
    Execute Command           sysbus WriteDoubleWord ${ADC_CR} ${CR_ADEN_ADSTART}

Acknowledge Conversion
    # Clearing EOC is how software reports that it has read the converted value,
    # and it is what makes the ADC move on to the next entry of the sequence.
    Execute Command           sysbus WriteDoubleWord ${ADC_ISR} ${ISR_EOC}
    Execute Command           emulation RunFor "0.001"

*** Test Cases ***
Should Hold The Programmed Channel Sequence
    [Documentation]    With the channel sequencer selected, CHSELR holds eight
    ...                4-bit sequence entries, so software must be able to write
    ...                and read back the full 32-bit value. The stock model always
    ...                builds CHSELR as one flag per channel, so the entries above
    ...                the channel count are dropped and CHSELR reads back
    ...                0x0007FFF1 on unfixed Renode.
    Load Machine
    Enable ADC
    Select Channel Sequencer
    Program Sequence Of Channel 1

    ${chselr}=    Execute Command    sysbus ReadDoubleWord ${ADC_CHSELR}
    Should Contain            ${chselr}    0xFFFFFFF1    ignore_case=True

Should Signal End Of Sequence After The Last Entry
    [Documentation]    The programmed sequence holds a single entry, so the ADC
    ...                must report end of sequence (ISR.EOSEQ) once software
    ...                acknowledges the first conversion. The stock model reads
    ...                CHSELR as the bitmask 0x0007FFF1 and keeps converting the
    ...                channels whose bits are set, so EOSEQ stays clear on
    ...                unfixed Renode.
    Load Machine
    Enable ADC
    Select Channel Sequencer
    Program Sequence Of Channel 1
    Start Conversion
    Acknowledge Conversion

    ${isr}=    Execute Command    sysbus ReadDoubleWord ${ADC_ISR}
    Should Be True            (int('''${isr}''', 16) & 0x8) == 0x8

Should Stop Converting After The Last Sequence Entry
    [Documentation]    Once the sequence is over, the conversion is no longer in
    ...                progress and CR.ADSTART must read 0. The stock model still
    ...                has channels left in the bitmask it read from CHSELR, so
    ...                CR reads back 0x00000005 on unfixed Renode.
    Load Machine
    Enable ADC
    Select Channel Sequencer
    Program Sequence Of Channel 1
    Start Conversion
    Acknowledge Conversion

    ${cr}=    Execute Command    sysbus ReadDoubleWord ${ADC_CR}
    Should Contain            ${cr}    0x00000001    ignore_case=True
