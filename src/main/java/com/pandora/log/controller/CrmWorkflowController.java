package com.pandora.log.controller;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.pandora.log.common.ApiResponse;
import com.pandora.log.common.PageResult;
import com.pandora.log.service.CrmWorkflowService;
import com.pandora.log.service.CrmWorkflowService.OfflineOrderDto;
import com.pandora.log.service.CrmWorkflowService.OfflineOrderInput;
import com.pandora.log.service.CrmWorkflowService.ServiceRequestDto;
import com.pandora.log.service.CrmWorkflowService.ServiceRequestInput;

@RestController
@RequestMapping("/api/crm/customers/{customerId}")
public class CrmWorkflowController {
    private final CrmWorkflowService service;

    public CrmWorkflowController(CrmWorkflowService service) { this.service = service; }

    @GetMapping("/offline-orders")
    public ApiResponse<PageResult<OfflineOrderDto>> orders(@PathVariable Long customerId,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.offlineOrders(customerId, page, size));
    }

    @PostMapping("/offline-orders")
    public ApiResponse<OfflineOrderDto> createOrder(@PathVariable Long customerId,
            @RequestBody OfflineOrderInput input) {
        return ApiResponse.success(service.createOrder(customerId, input));
    }

    @PutMapping("/offline-orders/{orderId}")
    public ApiResponse<OfflineOrderDto> updateOrder(@PathVariable Long customerId,
            @PathVariable Long orderId, @RequestBody OfflineOrderInput input) {
        return ApiResponse.success(service.updateOrder(customerId, orderId, input));
    }

    @GetMapping("/service-requests")
    public ApiResponse<PageResult<ServiceRequestDto>> requests(@PathVariable Long customerId,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.serviceRequests(customerId, page, size));
    }

    @PostMapping("/service-requests")
    public ApiResponse<ServiceRequestDto> submit(@PathVariable Long customerId,
            @RequestBody ServiceRequestInput input) {
        return ApiResponse.success(service.submitRequest(customerId, input));
    }
}
