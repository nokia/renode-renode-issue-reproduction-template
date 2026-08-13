*** Variables ***
${SCRIPT}                     ${CURDIR}/test.resc

# STM32WBA EXTI registers (EXTI base 0x46022000)
${EXTI_RTSR1}                 0x46022000
${EXTI_FTSR1}                 0x46022004
${EXTI_RPR1}                  0x4602200C
${EXTI_FPR1}                  0x46022010

# GPIO port A bit set/reset register (port base 0x42020000)
${GPIO_BSRR}                  0x42020018

# EXTI line 0 is driven by GPIO port A pin 0. In BSRR the low half sets a pin
# and the high half resets it.
${LINE_0_SET}                 0x00000001
${LINE_0_RESET}               0x00010000

${PENDING}                    0x00000001
${NOT_PENDING}                0x00000000

*** Keywords ***
Load Machine
    Execute Script            ${SCRIPT}

Enable Rising Trigger On Line 0
    Execute Command           sysbus WriteDoubleWord ${EXTI_RTSR1} ${LINE_0_SET}

Enable Falling Trigger On Line 0
    Execute Command           sysbus WriteDoubleWord ${EXTI_FTSR1} ${LINE_0_SET}

Drive Rising Edge On Port A Pin 0
    # Setting the pin makes the GPIO port drive its output high, which the EXTI
    # receives as a rising edge on line 0.
    Execute Command           sysbus WriteDoubleWord ${GPIO_BSRR} ${LINE_0_SET}

Drive Falling Edge On Port A Pin 0
    # Drive the pin high first so that resetting it produces a falling edge.
    # With only the falling trigger enabled the rising transition is ignored.
    Execute Command           sysbus WriteDoubleWord ${GPIO_BSRR} ${LINE_0_SET}
    Execute Command           sysbus WriteDoubleWord ${GPIO_BSRR} ${LINE_0_RESET}

Pending Register Should Read
    [Arguments]               ${register}    ${expected}
    ${value}=    Execute Command    sysbus ReadDoubleWord ${register}
    Should Contain            ${value}    ${expected}    ignore_case=True

*** Test Cases ***
Should Record Rising Edge In Rising Pending Register
    [Documentation]    A rising edge on a line configured for rising-edge
    ...                detection must set the matching bit in the rising pending
    ...                register. On unfixed Renode the edge direction never
    ...                reaches the register selection, so EXTI_RPR1 stays clear
    ...                and this fails.
    Load Machine
    Enable Rising Trigger On Line 0
    Drive Rising Edge On Port A Pin 0

    Pending Register Should Read    ${EXTI_RPR1}    ${PENDING}

Should Not Record Rising Edge In Falling Pending Register
    [Documentation]    Falling-edge detection is disabled, so a rising edge must
    ...                leave EXTI_FPR1 clear. On unfixed Renode every edge is
    ...                reported as falling, so this fails.
    Load Machine
    Enable Rising Trigger On Line 0
    Drive Rising Edge On Port A Pin 0

    Pending Register Should Read    ${EXTI_FPR1}    ${NOT_PENDING}

Should Record Falling Edge In Falling Pending Register
    [Documentation]    A falling edge on a line configured for falling-edge
    ...                detection must set the matching bit in EXTI_FPR1. This
    ...                passes on unfixed Renode, where the falling register is
    ...                selected unconditionally, and guards against a fix that
    ...                only inverts that selection.
    Load Machine
    Enable Falling Trigger On Line 0
    Drive Falling Edge On Port A Pin 0

    Pending Register Should Read    ${EXTI_FPR1}    ${PENDING}

Should Not Record Falling Edge In Rising Pending Register
    [Documentation]    Rising-edge detection is disabled, so a falling edge must
    ...                leave EXTI_RPR1 clear. This also passes on unfixed Renode
    ...                and guards the same regression from the other side.
    Load Machine
    Enable Falling Trigger On Line 0
    Drive Falling Edge On Port A Pin 0

    Pending Register Should Read    ${EXTI_RPR1}    ${NOT_PENDING}
