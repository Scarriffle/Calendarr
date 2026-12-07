package com.scarriffle.calendarr.data

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * The writer's date format must be one the reader parses back, or a birthday
 * written into a contact would come back as a different day (or not at all) on
 * the next sync.
 */
class ContactBirthdayDateTest {

    @Test
    fun `round trips with a known year`() {
        val s = ContactsWriter.formatDate(month = 3, day = 7, year = 1984)
        assertEquals("1984-03-07", s)
        assertEquals(Triple(1984, 3, 7), ContactsReader.parseDate(s))
    }

    @Test
    fun `round trips without a year`() {
        val s = ContactsWriter.formatDate(month = 12, day = 24, year = null)
        assertEquals("--12-24", s)
        assertEquals(Triple(null, 12, 24), ContactsReader.parseDate(s))
    }

    @Test
    fun `a year of zero counts as unknown`() {
        val s = ContactsWriter.formatDate(month = 1, day = 1, year = 0)
        assertEquals("--01-01", s)
        assertEquals(Triple(null, 1, 1), ContactsReader.parseDate(s))
    }
}
