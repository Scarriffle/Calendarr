package com.scarriffle.calendarr.ui.theme

import androidx.compose.material3.Typography
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import com.scarriffle.calendarr.R

/**
 * Manrope, bundled with the app rather than the platform's font: the clients
 * should look alike, not native (docs/DESIGN.md, "Redesign 12/2026"). Licence
 * OFL, shipped as `res/raw/manrope_ofl.txt`, from github.com/googlefonts/manrope.
 *
 * The weights are the ones the tokens list (400–800). A weight that is asked
 * for and not here is synthesised by the renderer, which looks worse than
 * picking the nearest file — so keep this in step with `res/font/`.
 */
val Manrope = FontFamily(
    Font(R.font.manrope_regular, FontWeight.Normal),
    Font(R.font.manrope_medium, FontWeight.Medium),
    Font(R.font.manrope_semibold, FontWeight.SemiBold),
    Font(R.font.manrope_bold, FontWeight.Bold),
    Font(R.font.manrope_extrabold, FontWeight.ExtraBold),
)

/**
 * Material 3 has no "font family for everything" setting, so each style is
 * copied with the family applied. Sizes and line heights stay Material's —
 * the redesign changes the face, not the scale.
 */
fun manropeTypography(): Typography {
    val d = Typography()
    return Typography(
        displayLarge = d.displayLarge.copy(fontFamily = Manrope),
        displayMedium = d.displayMedium.copy(fontFamily = Manrope),
        displaySmall = d.displaySmall.copy(fontFamily = Manrope),
        headlineLarge = d.headlineLarge.copy(fontFamily = Manrope),
        headlineMedium = d.headlineMedium.copy(fontFamily = Manrope),
        headlineSmall = d.headlineSmall.copy(fontFamily = Manrope),
        titleLarge = d.titleLarge.copy(fontFamily = Manrope),
        titleMedium = d.titleMedium.copy(fontFamily = Manrope),
        titleSmall = d.titleSmall.copy(fontFamily = Manrope),
        bodyLarge = d.bodyLarge.copy(fontFamily = Manrope),
        bodyMedium = d.bodyMedium.copy(fontFamily = Manrope),
        bodySmall = d.bodySmall.copy(fontFamily = Manrope),
        labelLarge = d.labelLarge.copy(fontFamily = Manrope),
        labelMedium = d.labelMedium.copy(fontFamily = Manrope),
        labelSmall = d.labelSmall.copy(fontFamily = Manrope),
    )
}
