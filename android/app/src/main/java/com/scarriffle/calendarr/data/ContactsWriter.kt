package com.scarriffle.calendarr.data

import android.Manifest
import android.content.ContentProviderOperation
import android.content.Context
import android.content.pm.PackageManager
import android.provider.ContactsContract
import androidx.core.content.ContextCompat
import java.util.Locale

/**
 * Writes a contact's birthday back to the address book — the counterpart to
 * [ContactsReader], mirroring `setContactBirthday` in the iOS BirthdaysImporter.
 *
 * targetSdk is 35, so the direct write via WRITE_CONTACTS still works.
 *
 * shortcut: no ACTION_EDIT fallback — the event payload carries the source
 * device but not the contact id, so the system editor cannot be opened for the
 * right contact. Without the permission a removal is reported as "failed" and
 * the server hides the row instead. Upgrade when targetSdk reaches 36, where
 * Google blocks the direct write: let the server send the contact id too.
 */
object ContactsWriter {

    fun canWrite(context: Context): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.WRITE_CONTACTS) ==
            PackageManager.PERMISSION_GRANTED

    /**
     * Sets the contact's birthday, or removes it when [month] is null. False when
     * the permission is missing, the contact is gone or its account refuses the
     * change — the caller then reports "failed" to the server.
     *
     * A removal on an already-deleted contact counts as done, like on iOS.
     */
    fun setBirthday(context: Context, contactId: String, month: Int?, day: Int?, year: Int?): Boolean {
        if (!canWrite(context)) return false
        val rowId = birthdayRowId(context, contactId)
        val removing = month == null || day == null
        if (rowId == null && removing) {
            // Nothing to remove: either already gone or the contact itself is.
            return true
        }
        val ops = arrayListOf<ContentProviderOperation>()
        if (removing) {
            ops.add(
                ContentProviderOperation.newDelete(ContactsContract.Data.CONTENT_URI)
                    .withSelection("${ContactsContract.Data._ID} = ?", arrayOf(rowId.toString()))
                    .build()
            )
        } else {
            val value = formatDate(month!!, day!!, year)
            if (rowId != null) {
                ops.add(
                    ContentProviderOperation.newUpdate(ContactsContract.Data.CONTENT_URI)
                        .withSelection("${ContactsContract.Data._ID} = ?", arrayOf(rowId.toString()))
                        .withValue(ContactsContract.CommonDataKinds.Event.START_DATE, value)
                        .build()
                )
            } else {
                val rawId = rawContactId(context, contactId) ?: return false
                ops.add(
                    ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                        .withValue(ContactsContract.Data.RAW_CONTACT_ID, rawId)
                        .withValue(
                            ContactsContract.Data.MIMETYPE,
                            ContactsContract.CommonDataKinds.Event.CONTENT_ITEM_TYPE
                        )
                        .withValue(
                            ContactsContract.CommonDataKinds.Event.TYPE,
                            ContactsContract.CommonDataKinds.Event.TYPE_BIRTHDAY
                        )
                        .withValue(ContactsContract.CommonDataKinds.Event.START_DATE, value)
                        .build()
                )
            }
        }
        // A read-only account throws here instead of reporting zero rows, so the
        // failure must not be swallowed silently — the caller needs the false.
        return runCatching {
            val res = context.contentResolver.applyBatch(ContactsContract.AUTHORITY, ops)
            res.isNotEmpty() && res.all { (it.count ?: 0) > 0 || it.uri != null }
        }.getOrDefault(false)
    }

    /** Same shape the reader parses back: "yyyy-MM-dd", or "--MM-dd" without a year. */
    internal fun formatDate(month: Int, day: Int, year: Int?): String =
        // Locale.ROOT: the contacts provider wants ASCII digits, which a locale
        // with its own numerals would otherwise break.
        if (year != null && year > 0) String.format(Locale.ROOT, "%04d-%02d-%02d", year, month, day)
        else String.format(Locale.ROOT, "--%02d-%02d", month, day)

    private fun birthdayRowId(context: Context, contactId: String): Long? =
        queryFirstLong(
            context,
            ContactsContract.Data.CONTENT_URI,
            ContactsContract.Data._ID,
            "${ContactsContract.Data.CONTACT_ID} = ? AND ${ContactsContract.Data.MIMETYPE} = ? AND " +
                "${ContactsContract.CommonDataKinds.Event.TYPE} = ?",
            arrayOf(
                contactId,
                ContactsContract.CommonDataKinds.Event.CONTENT_ITEM_TYPE,
                ContactsContract.CommonDataKinds.Event.TYPE_BIRTHDAY.toString(),
            ),
        )

    private fun rawContactId(context: Context, contactId: String): Long? =
        queryFirstLong(
            context,
            ContactsContract.RawContacts.CONTENT_URI,
            ContactsContract.RawContacts._ID,
            "${ContactsContract.RawContacts.CONTACT_ID} = ?",
            arrayOf(contactId),
        )

    private fun queryFirstLong(
        context: Context,
        uri: android.net.Uri,
        column: String,
        selection: String,
        args: Array<String>,
    ): Long? = runCatching {
        context.contentResolver.query(uri, arrayOf(column), selection, args, null)?.use { c ->
            if (c.moveToFirst()) c.getLong(0) else null
        }
    }.getOrNull()
}
