function [T_act_mm, E_act_mm, Ks, Kr, out] = calc_actual_etc(...
    C, cl, k, Kcb_k, Kcmax_k, Zr_k_m, fc_k, Dr_prev_mm, De_prev_mm)
% CALC_ACTUAL_ETC  Calcula evapotranspiración ACTUAL (con Kr y Ks)
%
% Este script implementa el balance FAO-56 completo con reducciones
% por estrés hídrico (Ks) y secado del suelo (Kr).
%
% Entradas:
%   C          : struct de configuración
%   cl         : struct de clima
%   k          : índice de día
%   Kcb_k      : Kcb del día k
%   Kcmax_k    : Kcmax del día k
%   Zr_k_m     : profundidad radicular [m]
%   fc_k       : fracción de cobertura [0-1]
%   Dr_prev_mm : agotamiento zona radicular inicio día [mm]
%   De_prev_mm : agotamiento capa superficial inicio día [mm]
%
% Salidas:
%   T_act_mm : transpiración actual [mm/d]
%   E_act_mm : evaporación actual [mm/d]
%   Ks       : coeficiente de estrés hídrico [-]
%   Kr       : coeficiente de reducción de evaporación [-]
%   out      : struct con detalles

% ---------- 0) Datos básicos ----------
ET0_k = cl.daily.ET0_mm(k);
theta_fc = C.fao.theta_fc;
theta_wp = C.fao.theta_wp;
Zr_k_mm  = Zr_k_m * 1000;

% Parámetros capa superficial
TEW_mm = C.fao.TEW_mm;
REW_mm = C.fao.REW_mm;
p_base = C.fao.p_base;

% ---------- 1) TAW y RAW ----------
% Ecuación 82 (pág. 162)
TAW_mm = 1000 * (theta_fc - theta_wp) * Zr_k_m;  % [mm]

% Ajuste de p según demanda evaporativa (Tabla 22, pág. 162)
% Primero estimamos ETc_pot
T_pot_est = Kcb_k * ET0_k;

% Calcular fw y few como en script 1
if C.cultivo.riego_bajo_follaje && fc_k > 0.01
    fw = min(1, fc_k + (1 - fc_k) / 2);
else
    fw = C.fao.fw_irrig;
end
few = min(1 - fc_k, fw);

Ke_pot_est = min(Kcmax_k - Kcb_k, few * Kcmax_k);
E_pot_est = Ke_pot_est * ET0_k;
ETc_pot_est = T_pot_est + E_pot_est;

% Ajustar p (Tabla 22, pág. 162)
p_ajustado = p_base + 0.04 * (5 - ETc_pot_est);
p_ajustado = max(0.1, min(0.8, p_ajustado));

% Ecuación 83 (pág. 162)
RAW_mm = p_ajustado * TAW_mm;

% ---------- 2) Ks (coeficiente de estrés) ----------
% Ecuación 84 (pág. 169)
if Dr_prev_mm <= RAW_mm
    Ks = 1.0;
else
    Ks = (TAW_mm - Dr_prev_mm) / max(TAW_mm - RAW_mm, 1e-6);
    Ks = max(0, min(Ks, 1.0));
end

% ---------- 3) Kr (coeficiente de reducción de evaporación) ----------
% Ecuación 74 (pág. 146)
if De_prev_mm <= REW_mm
    Kr = 1.0;
else
    Kr = (TEW_mm - De_prev_mm) / max(TEW_mm - REW_mm, 1e-6);
    Kr = max(0, min(Kr, 1.0));
end

% ---------- 4) Ke (coeficiente de evaporación ACTUAL) ----------
% Ecuación 71 (pág. 145) - CON Kr
Ke_term1 = Kr * (Kcmax_k - Kcb_k);
Ke_term2 = few * Kcmax_k;  % Usar few (considera sombreado)
Ke = min(Ke_term1, Ke_term2);
Ke = max(Ke, 0);

% ---------- 5) Componentes actuales ----------
% Ecuación 69 (pág. 144) - Transpiración
T_act_mm = Ks * Kcb_k * ET0_k;

% Ecuación 69 (pág. 144) - Evaporación
E_act_mm = Ke * ET0_k;

% ETc actual total
ETc_act_mm = T_act_mm + E_act_mm;

% ---------- 6) Salida detallada ----------
out = struct();
out.ET0_mm      = ET0_k;
out.TAW_mm      = TAW_mm;
out.RAW_mm      = RAW_mm;
out.p_ajustado  = p_ajustado;
out.Dr_prev_mm  = Dr_prev_mm;
out.De_prev_mm  = De_prev_mm;
out.Ks          = Ks;
out.Kr          = Kr;
out.fc_k        = fc_k;
out.fw          = fw;
out.few         = few;
out.Ke          = Ke;
out.T_act_mm    = T_act_mm;
out.E_act_mm    = E_act_mm;
out.ETc_act_mm  = ETc_act_mm;
out.REW_mm      = REW_mm;
out.TEW_mm      = TEW_mm;
out.Zr_k_m      = Zr_k_m;

fprintf('  [Actual] Ks=%.2f, Kr=%.2f, few=%.2f, T_act=%.2f, E_act=%.2f mm\n', ...
        Ks, Kr, few, T_act_mm, E_act_mm);

end