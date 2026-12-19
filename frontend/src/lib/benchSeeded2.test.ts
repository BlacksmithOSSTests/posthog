import { benchTriple } from './benchSeeded2Helper'

describe('benchTriple', () => {
    it('triples a number', () => {
        expect(benchTriple(2)).toBe(6)
    })
})
