import { benchDouble } from './benchSeededHelper'

describe('benchDouble', () => {
    it('doubles a number', () => {
        expect(benchDouble(2)).toBe(4)
    })
})
