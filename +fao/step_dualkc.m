function [Ks, Ke, Kr, ETc_pot_mm, ETc_act_mm, out] = step_dualkc( ...
    C, cl, k, Dr_prev_mm, De_prev_mm, Kcb_k, Kcmax_k, Zr_k_m, Pe_mm, Ie_mm)
% FAO_DAILY_ETC  Cálculo diario de ETc con el enfoque dual Kc (FAO-56)
% para un día específico k.
%
% Entradas:
%   C          : struct de configuración (config.m), con:
%                  C.fao.theta_fc, C.fao.theta_wp, C.fao.REW_mm,
%                  C.fao.TEW_mm, C.fao.p_base, C.fao.fw_irrig, ...
%   cl         : struct de clima con cl.daily.ET0_mm (al menos)
%   k          : índice de día (entero) en cl.daily
%   Dr_prev_mm : agotamiento en la zona radicular al inicio del día k [mm]
%   De_prev_mm : agotamiento en la capa superficial al inicio del día k [mm]
%   Kcb_k      : Kcb (basal, ya ajustado climáticamente) del día k
%   Kcmax_k    : Kcmax del día k (salida de kcb_curve)
%   Zr_k_m     : profundidad efectiva de raíces en el día k [m]
%   Pe_mm      : precipitación efectiva (que moja el suelo) del día k [mm]
%   Ie_mm      : riego efectivo del día k [mm]
%
% Salidas:
%   Ks         : coeficiente de estrés de la zona radicular
%   Ke         : coeficiente de evaporación del suelo
%   Kr         : coeficiente de reducción de evaporación (FAO-56)
%   ETc_pot_mm : ETc potencial diaria [mm] = (Kcb + Ke)*ET0
%   ETc_act_mm : ETc actual diaria [mm] = (Ks*Kcb + Ke)*ET0
%   out        : struct con despiece (TAW, RAW, T_a, E_a, Dr_next, De_next, ...)
%
% Referencias FAO-56:
%   - Dual Kc: Cap. 7
%   - Ks (estrés): ecuación tipo RAW/TAW
%   - Kr y Ke: ecuaciones con REW, TEW y Kcmax
%   - TEW, REW: ya calculados en C.fao (evap_layer_params)

% ---------------- 0) Datos básicos del día k ----------------
ET0_k = cl.daily.ET0_mm(k);      % ET0 diaria [mm/día]

% Profundidad de raíces Zr_k [m] -> [mm] de lámina de agua total disponible:
theta_fc = C.fao.theta_fc;       % [m3/m3]
theta_wp = C.fao.theta_wp;       % [m3/m3]
Zr_k_mm  = Zr_k_m * 1000;        % m -> mm de suelo

% Agua total disponible en la zona radicular (TAW) [mm]
TAW_mm = (theta_fc - theta_wp) * Zr_k_mm;   % Eq. FAO TAW = 1000(θfc-θwp)Zr

% Fracción p (para RAW).
p = C.fao.p_base;
RAW_mm = p * TAW_mm;             % RAW [mm]

% Agua total y fácilmente evaporable en la capa superficial
TEW_mm = C.fao.TEW_mm;           % [mm]
REW_mm = C.fao.REW_mm;           % [mm]

fw     = C.fao.fw_irrig;         % fracción de superficie humedecida (goteo/aspersión)

% ---------------- 1) Ks (coeficiente de estrés radicular) ---------------
% Dr_prev_mm es el agotamiento al inicio del día.
if Dr_prev_mm <= RAW_mm
    Ks = 1.0;
else
    Ks = (TAW_mm - Dr_prev_mm) / max(TAW_mm - RAW_mm, 1e-6);
    Ks = max(min(Ks,1.0), 0.0);
end

% ---------------- 2) Kr (coeficiente de reducción de evaporación) -------
% De_prev_mm es el agotamiento en la capa superficial al inicio del día.
if De_prev_mm <= REW_mm
    Kr = 1.0;
else
    Kr = (TEW_mm - De_prev_mm) / max(TEW_mm - REW_mm, 1e-6);
    Kr = max(min(Kr,1.0), 0.0);
end

% ---------------- 3) Ke (coeficiente de evaporación de suelo) -----------
% FAO-56 (Cap. 7):
%   Ke = min( Kr * (Kcmax - Kcb), fw * Kcmax )
Ke1 = Kr * max(Kcmax_k - Kcb_k, 0);
Ke2 = fw * Kcmax_k;
Ke  = min(Ke1, Ke2);
Ke  = max(Ke, 0);   % seguridad

% Para HYDRUS (SIN Kr, solo límite físico):
Ke_hydrus = min(max(Kcmax_k - Kcb_k, 0), fw * Kcmax_k);
Ke_hydrus = max(Ke_hydrus, 0);

% ---------------- 4) ETc potencial y actual -----------------------------
% Evaporación y transpiración potenciales:
T_pot_mm = Kcb_k * ET0_k;        % T_pot = Kcb * ET0
E_pot_mm = Ke    * ET0_k;        % E_pot = Ke  * ET0
E_pot_hydrus_mm = Ke_hydrus * ET0_k;      % Para HYDRUS (sin Kr)

ETc_pot_mm = T_pot_mm + E_pot_mm;
% Corrección de p_base y cálculo de RAW_mm
p_ajustado = p + 0.04 * (5 - ETc_pot_mm);
p_ajustado = max(0.1, min(0.8, p_ajustado));  % Límites FAO
RAW_mm = p_ajustado * TAW_mm;
% Evaporación y transpiración actuales:
T_act_mm = Ks * T_pot_mm;        % T_act = Ks * Kcb * ET0
E_act_mm = E_pot_mm;             % E no se ve afectada por Ks (ya limitada por Kr)

ETc_act_mm = T_act_mm + E_act_mm;

% ---------------- 6) Rellenar struct de salida --------------------------
out = struct();
out.ET0_mm     = ET0_k;
out.TAW_mm     = TAW_mm;
out.RAW_mm     = RAW_mm;
out.T_pot_mm   = T_pot_mm;
out.E_pot_mm   = E_pot_mm;
out.T_act_mm   = T_act_mm;
out.E_act_mm   = E_act_mm;
out.Dr_prev_mm = Dr_prev_mm;
out.De_prev_mm = De_prev_mm;
out.Kcb_k      = Kcb_k;
out.Kcmax_k    = Kcmax_k;
out.Zr_k_m     = Zr_k_m;
out.REW_mm     = REW_mm;
out.TEW_mm     = TEW_mm;
out.fw         = fw;
out.E_pot_hydrus_mm = E_pot_hydrus_mm;

end