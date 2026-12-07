package com.scarriffle.calendarr.ui.event

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cake
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.Undo
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Divider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import com.scarriffle.calendarr.domain.model.CalEvent
import com.scarriffle.calendarr.ui.L10n
import com.scarriffle.calendarr.ui.LocalLang
import com.scarriffle.calendarr.ui.calendar.localDate
import com.scarriffle.calendarr.ui.tr
import com.scarriffle.calendarr.util.colorFromHex
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/**
 * Detail screen for a birthday that comes from the address book — the Android
 * counterpart of the iOS `BirthdayDetailView`. Such a birthday cannot be edited
 * or deleted like an event (the next sync would bring it back): only the date
 * can change, and removing asks why. The server stores the decision and the
 * device the birthday came from writes it into the contact.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BirthdayDetailScreen(
    event: CalEvent,
    fromThisDevice: Boolean,
    onClose: () -> Unit,
    onAction: (action: String, reason: String?, month: Int?, day: Int?, year: Int?) -> Unit,
) {
    val lang = LocalLang.current
    val loc = L10n.locale(lang)
    val accent = colorFromHex(event.effectiveColor)
    val date = localDate(event.startDate)
    val state = event.birthdayState
    val pending = state == "remove" || state == "set_date"

    var showReasons by remember { mutableStateOf(false) }
    var showDeceased by remember { mutableStateOf(false) }
    var showDate by remember { mutableStateOf(false) }

    val dayText = DateTimeFormatter.ofPattern("EEEE, d. MMM", loc).format(date)
    val subtitle = when {
        state == "memorial" -> "${tr("bday.memorial")} · $dayText"
        event.birthYear != null && date.year - event.birthYear >= 0 ->
            "${tr("bday.turns", date.year - event.birthYear)} · $dayText"
        else -> dayText
    }
    val bornText = DateTimeFormatter
        .ofPattern(if (event.birthYear != null) "d. MMMM yyyy" else "d. MMMM", loc)
        .format(if (event.birthYear != null) date.withYear(event.birthYear) else date)
    val initials = event.title.trim().split(" ").filter { it.isNotBlank() }
        .take(2).mapNotNull { it.firstOrNull()?.uppercase() }.joinToString("")

    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
        Scaffold(
            topBar = {
                TopAppBar(
                    title = { Text(tr("bday.label")) },
                    navigationIcon = {
                        IconButton(onClick = onClose) {
                            Icon(Icons.Filled.Close, contentDescription = tr("common.close"))
                        }
                    },
                )
            },
        ) { padding ->
            Column(
                Modifier.fillMaxSize().padding(padding)
                    .verticalScroll(rememberScrollState()).padding(20.dp),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(
                        Modifier.size(56.dp).clip(CircleShape)
                            .background(accent.copy(alpha = 0.22f)),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (initials.isNotEmpty()) {
                            Text(
                                initials, color = accent,
                                style = MaterialTheme.typography.titleMedium,
                                fontWeight = FontWeight.Bold,
                            )
                        } else {
                            Icon(Icons.Filled.Cake, contentDescription = null, tint = accent)
                        }
                    }
                    Spacer(Modifier.width(14.dp))
                    Column(Modifier.weight(1f)) {
                        Text(
                            event.title,
                            style = MaterialTheme.typography.headlineSmall,
                            fontWeight = FontWeight.Bold,
                            textDecoration = if (state == "remove") TextDecoration.LineThrough else null,
                            color = if (state == "remove") MaterialTheme.colorScheme.onSurfaceVariant
                                else MaterialTheme.colorScheme.onSurface,
                        )
                        Text(
                            subtitle,
                            style = MaterialTheme.typography.bodyMedium,
                            fontWeight = FontWeight.SemiBold,
                            color = if (pending) MaterialTheme.colorScheme.onSurfaceVariant else accent,
                        )
                    }
                }

                if (pending) {
                    Spacer(Modifier.height(16.dp))
                    Row(
                        Modifier.fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(MaterialTheme.colorScheme.tertiaryContainer)
                            .padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(
                            Icons.Filled.Schedule, contentDescription = null,
                            tint = MaterialTheme.colorScheme.onTertiaryContainer,
                        )
                        Spacer(Modifier.width(10.dp))
                        Text(
                            tr(if (state == "remove") "bday.pending_remove" else "bday.pending_date"),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onTertiaryContainer,
                        )
                    }
                }

                Spacer(Modifier.height(20.dp))
                Column(
                    Modifier.fillMaxWidth()
                        .clip(RoundedCornerShape(16.dp))
                        .background(MaterialTheme.colorScheme.surfaceVariant)
                        .padding(horizontal = 14.dp),
                ) {
                    BirthdayRow(
                        Icons.Filled.CalendarMonth, bornText,
                        tr(if (event.birthYear == null) "bday.born_noyear" else "bday.born"),
                    )
                    Divider()
                    BirthdayRow(
                        Icons.Filled.Person, tr("bday.contact", event.title),
                        tr(if (fromThisDevice) "bday.from_this_device" else "bday.from_other_device"),
                    )
                }

                Spacer(Modifier.height(16.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(
                        Icons.Filled.Lock, contentDescription = null,
                        modifier = Modifier.size(16.dp),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.width(8.dp))
                    Text(
                        tr("bday.lock_note"),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }

                Spacer(Modifier.height(24.dp))
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (pending) {
                        ActionButton(Icons.Filled.Undo, tr("bday.undo")) {
                            onAction("undo", null, null, null, null)
                        }
                    } else {
                        ActionButton(Icons.Filled.Edit, tr("bday.change_date")) { showDate = true }
                        ActionButton(
                            Icons.Filled.Delete, tr("bday.remove"),
                            destructive = true,
                        ) { showReasons = true }
                    }
                }
            }
        }
    }

    if (showReasons) {
        ChoiceDialog(
            title = tr("bday.reason_title"),
            onDismiss = { showReasons = false },
            choices = listOf(
                tr("bday.reason_deceased") to { showReasons = false; showDeceased = true },
                tr("bday.reason_no_contact") to {
                    showReasons = false
                    onAction("remove", "no_contact", null, null, null)
                },
                tr("bday.reason_wrong_date") to { showReasons = false; showDate = true },
            ),
        )
    }

    if (showDeceased) {
        ChoiceDialog(
            title = tr("bday.reason_deceased"),
            onDismiss = { showDeceased = false },
            choices = listOf(
                tr("bday.keep_memorial") to {
                    showDeceased = false
                    onAction("memorial", null, null, null, null)
                },
                tr("bday.remove_fully") to {
                    showDeceased = false
                    onAction("remove", "deceased", null, null, null)
                },
            ),
        )
    }

    if (showDate) {
        BirthdayDateDialog(
            initial = date,
            yearKnown = event.birthYear != null,
            initialYear = event.birthYear,
            onDismiss = { showDate = false },
            onSave = { month, day, year ->
                showDate = false
                onAction("set_date", null, month, day, year)
            },
        )
    }
}

@Composable
private fun BirthdayRow(icon: ImageVector, main: String, sub: String) {
    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), verticalAlignment = Alignment.Top) {
        Icon(
            icon, contentDescription = null, modifier = Modifier.size(20.dp),
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(main, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
            Text(
                sub, style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun ActionButton(
    icon: ImageVector,
    title: String,
    destructive: Boolean = false,
    onClick: () -> Unit,
) {
    OutlinedButton(onClick = onClick, modifier = Modifier.fillMaxWidth().height(48.dp)) {
        Icon(
            icon, contentDescription = null, modifier = Modifier.size(18.dp),
            tint = if (destructive) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface,
        )
        Spacer(Modifier.width(10.dp))
        Text(
            title, fontWeight = FontWeight.SemiBold,
            color = if (destructive) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface,
        )
    }
}

/** Stand-in for the iOS confirmation dialog: a title and one button per choice. */
@Composable
private fun ChoiceDialog(
    title: String,
    onDismiss: () -> Unit,
    choices: List<Pair<String, () -> Unit>>,
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                choices.forEach { (label, action) ->
                    TextButton(onClick = action, modifier = Modifier.fillMaxWidth()) { Text(label) }
                }
            }
        },
        confirmButton = {},
        dismissButton = { TextButton(onClick = onDismiss) { Text(tr("common.cancel")) } },
    )
}

/** Date wheel plus "year unknown", like the iOS BirthdayDateSheet. The name is
 *  not editable here — it belongs to the contact. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun BirthdayDateDialog(
    initial: LocalDate,
    yearKnown: Boolean,
    initialYear: Int?,
    onDismiss: () -> Unit,
    onSave: (month: Int, day: Int, year: Int?) -> Unit,
) {
    var unknownYear by remember { mutableStateOf(!yearKnown) }
    val startDate = if (initialYear != null) initial.withYear(initialYear) else initial
    val dpState = rememberDatePickerState(
        initialSelectedDateMillis = startDate.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(),
    )
    DatePickerDialog(
        onDismissRequest = onDismiss,
        confirmButton = {
            TextButton(onClick = {
                val millis = dpState.selectedDateMillis
                if (millis != null) {
                    val d = Instant.ofEpochMilli(millis).atZone(ZoneOffset.UTC).toLocalDate()
                    onSave(d.monthValue, d.dayOfMonth, if (unknownYear) null else d.year)
                } else {
                    onDismiss()
                }
            }) { Text(tr("common.save")) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(tr("common.cancel")) } },
    ) {
        Column {
            DatePicker(state = dpState)
            FilterChip(
                selected = unknownYear,
                onClick = { unknownYear = !unknownYear },
                label = { Text(tr("birthday.year_unknown")) },
                modifier = Modifier.padding(horizontal = 24.dp),
            )
            Text(
                tr("bday.date_hint"),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp),
            )
        }
    }
}
