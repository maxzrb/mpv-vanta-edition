local function numbered_speakers(count)
    local items = {}
    for id = 0, count - 1 do
        items[#items + 1] = 'sp' .. tostring(id)
    end
    return table.concat(items, '-')
end

return {
    profiles = {
        '714-12',
        '714-16',
        '714-24',
        '916-wave',
        '916-host',
        '222-wave',
    },
    cases = {
        { name = 'preset-714-12',
          input = 'fl-fr-fc-lfe-bl-br-sl-sr-tfl-tfr-tbl-tbr' },
        { name = 'preset-714-16',
          input = 'fl-fr-fc-lfe-bl-br-sl-sr-tfl-tfr-tbl-tbr-na-na-na-na' },
        { name = 'preset-714-24',
          input = 'fl-fr-fc-lfe-bl-br-sl-sr-tfl-tfr-tbl-tbr-na-na-na-na-na-na-na-na-na-na-na-na' },
        { name = 'preset-916-wave',
          input = 'fl-fr-fc-lfe-bl-br-flc-frc-sl-sr-tfl-tfr-tbl-tbr-tsl-tsr' },
        { name = 'preset-916-host',
          input = 'fl-fr-fc-lfe-bl-br-sl-sr-flc-frc-tfl-tfr-tsl-tsr-tbl-tbr' },
        { name = 'preset-222-wave',
          input = 'fl-fr-fc-lfe-bl-br-flc-frc-bc-sl-sr-tc-tfl-tfc-tfr-tbl-tbc-tbr-lfe2-tsl-tsr-bfc-bfl-bfr' },
        { name = 'normalize-uppercase-spaces',
          input = ' FL, FR; FC  LFE BL BR SL SR TFL TFR TBL TBR NA NA NA NA ' },
        { name = 'custom-reordered-padding',
          input = 'na, TFL, FR, FL, NA' },
        { name = 'alias-22.2', input = '22.2' },
        { name = 'alias-stereo', input = 'stereo' },
        { name = 'numeric-six', input = '6' },
        { name = 'numeric-speaker-ids', input = 'sp0-sp1' },
        { name = 'valid-64-slots', input = numbered_speakers(64) },
        { name = 'invalid-duplicate', input = 'fl-fl-fc' },
        { name = 'invalid-unknown', input = 'fl-fr-bogus' },
        { name = 'invalid-all-na', input = 'na-na-na-na' },
        { name = 'invalid-count-nine', input = '9' },
        { name = 'invalid-count-65', input = '65' },
        { name = 'invalid-auto', input = 'auto' },
        { name = 'invalid-empty', input = '   ' },
        { name = 'invalid-65-slots', input = numbered_speakers(65) },
    },
}
