function nutrient_concentration_next = calc_concentrations(nutrient_concentration_k, water_fluxes, nutrient_params)
% CALC_CONCENTRATIONS: Modelo de balance de masas para N (Nivel Doctoral)
% Esta función calcula la evolución de [NH4, NO2, NO3] basándose en flujos hídricos.

    % --- 1. EXTRACCIÓN DE DATOS HÍDRICOS (Variables del compañero) ---
    R_k    = water_fluxes.R_k;    % Reserva al inicio del día (W_Res_prev)
    R_next = water_fluxes.R_next; % Reserva al final del día (W_Res_next_mm)
    
    
    
    I  = water_fluxes.I;  % Riego  (Ie_mm)
    T  = water_fluxes.T;  % Transpiración 
    DP = water_fluxes.DP; % Drenaje profundo (DP_mm)
    Ci = water_fluxes.I_conc; % [C_NH4, C_NO2, C_NO3] en el agua de riego
    
    % --- 2. ESTADOS ACTUALES (Día k) ---
    NH4_k = nutrient_concentration_k(1);
    NO2_k = nutrient_concentration_k(2);
    NO3_k = nutrient_concentration_k(3);

    % --- 3. FACTORES ESTEQUIOMÉTRICOS (Ratios de Pesos Moleculares) ---
    % Pesos: NH4+ (18.04), NO2- (46.01), NO3- (62.00)
    f_NH4_to_NO2 = 46.01 / 18.04; % Aumento de peso al pasar de Amonio a Nitrito (~2.55)
    f_NO2_to_NO3 = 62.00 / 46.01; % Aumento de peso al pasar de Nitrito a Nitrato (~1.35)

    % --- 4. ECUACIONES DE BALANCE DE MASA (X = Masa de soluto) ---
    % Se asume el modelo de mezcla perfecta en el volumen de control R.

    % AMONIO (C1)
    X_NH4 = ((1 - nutrient_params.mu1 - nutrient_params.mu1p)*R_k - T - DP) * NH4_k + I * Ci(1);
    NH4_next = X_NH4 / R_next;

    % NITRITO (C2)
    X_NO2 = ((1 - nutrient_params.mu2 - nutrient_params.mu2p)*R_k - T - DP) * NO2_k + ...
            (f_NH4_to_NO2*nutrient_params.mu1p * R_k * NH4_k) + I * Ci(2);
    NO2_next = X_NO2 / R_next;

    % NITRATO (C3)
    X_NO3 = ((1 - nutrient_params.mu3)*R_k - T - DP) * NO3_k + ...
            (f_NO2_to_NO3 *nutrient_params.mu2p * R_k * NO2_k) + I * Ci(3);
    NO3_next = X_NO3 / R_next;
    % 
    % % --- 4. SALIDA ---
    % % Aplicamos restricción de no-negatividad por realismo físico
    nutrient_concentration_next = max([NH4_next, NO2_next, NO3_next], 0);
end